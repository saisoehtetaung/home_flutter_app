import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.8';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
};

type MemberAction = 'create' | 'reset_password' | 'remove' | 'update';

type RequestBody = {
  action?: MemberAction;
  household_id?: string;
  member_id?: string;
  display_name?: string;
  email?: string;
  password?: string;
};

type AdminClient = ReturnType<typeof createClient>;

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get('SUPABASE_URL');
    const anonKey =
      Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY');
    const serviceKey =
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? Deno.env.get('SUPABASE_SECRET_KEY');

    if (!supabaseUrl || !anonKey || !serviceKey) {
      return json({ error: 'Function is not configured.' }, 500);
    }

    const authHeader = req.headers.get('Authorization') ?? '';
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const {
      data: { user },
      error: userError,
    } = await userClient.auth.getUser();
    if (userError || !user) {
      return json({ error: 'Sign in is required.' }, 401);
    }

    const body = (await req.json()) as RequestBody;
    const action = body.action;
    const householdId = body.household_id?.trim();
    if (!action || !householdId) {
      return json({ error: 'household_id and action are required.' }, 400);
    }

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: household, error: householdError } = await admin
      .from('households')
      .select('id, owner_id, deleted_at')
      .eq('id', householdId)
      .maybeSingle();
    if (householdError || !household || household.deleted_at) {
      return json({ error: 'Household not found.' }, 404);
    }
    if (household.owner_id != user.id) {
      return json({ error: 'Only the household owner can manage members.' }, 403);
    }

    if (action === 'create') {
      return await createMember(admin, user.id, householdId, body);
    }
    if (action === 'reset_password') {
      return await resetMemberPassword(admin, householdId, body);
    }
    if (action === 'update') {
      return await updateMember(admin, householdId, body);
    }
    if (action === 'remove') {
      return await removeMember(admin, householdId, body);
    }
    return json({ error: 'Unsupported action.' }, 400);
  } catch (error) {
    console.error('household-member-admin failed', error);
    return json({ error: 'Unable to manage household members.' }, 500);
  }
});

async function createMember(
  admin: AdminClient,
  ownerId: string,
  householdId: string,
  body: RequestBody,
) {
  const displayName = body.display_name?.trim() ?? '';
  const email = body.email?.trim().toLowerCase() ?? '';
  const password = body.password ?? '';
  if (!displayName || !email) {
    return json({ error: 'Name and email are required.' }, 400);
  }

  const existingUser = await findUserByEmail(admin, email);
  if (existingUser?.id === ownerId) {
    return json({ error: 'The household owner is already in this household.' }, 400);
  }

  let userId = existingUser?.id ?? null;
  let createdNewUser = false;
  const restoringOrphan =
    !!userId &&
    !(await userOwnsHousehold(admin, userId)) &&
    !(await userHasOtherActiveMembership(admin, userId, householdId));

  if (!userId || restoringOrphan) {
    if (password.length < 8) {
      return json(
        {
          error: restoringOrphan
            ? 'A password of at least 8 characters is required to restore this member.'
            : 'A password of at least 8 characters is required for a new member.',
        },
        400,
      );
    }
  }

  if (!userId) {
    const { data: created, error: createError } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      app_metadata: { household_role: 'member' },
    });
    if (createError || !created.user) {
      return json({ error: 'Unable to create the member account.' }, 400);
    }
    userId = created.user.id;
    createdNewUser = true;
  }

  const { data: membershipRows } = await admin
    .from('household_members')
    .select('id, deleted_at, role')
    .eq('household_id', householdId)
    .eq('user_id', userId);
  const existingMembership = (membershipRows ?? [])[0] as
    | { id: string; deleted_at: string | null; role: string }
    | undefined;

  if (existingMembership && !existingMembership.deleted_at) {
    return json({ error: 'This email is already a member of this household.' }, 409);
  }

  const now = new Date().toISOString();
  let memberId = existingMembership?.id ?? crypto.randomUUID();
  if (existingMembership) {
    const { error: restoreError } = await admin
      .from('household_members')
      .update({
        role: 'member',
        invited_by: ownerId,
        display_name: displayName,
        email,
        deleted_at: null,
        joined_at: now,
        updated_at: now,
      })
      .eq('id', existingMembership.id);
    if (restoreError) {
      if (createdNewUser) {
        await admin.auth.admin.deleteUser(userId);
      }
      return json({ error: 'Unable to restore the member to this household.' }, 400);
    }
  } else {
    const { error: insertError } = await admin.from('household_members').insert({
      id: memberId,
      household_id: householdId,
      user_id: userId,
      role: 'member',
      invited_by: ownerId,
      display_name: displayName,
      email,
      joined_at: now,
      created_at: now,
      updated_at: now,
    });
    if (insertError) {
      if (createdNewUser) {
        await admin.auth.admin.deleteUser(userId);
      }
      return json({ error: 'Unable to add the member to this household.' }, 400);
    }
  }

  if (restoringOrphan && !createdNewUser) {
    const { error: passwordError } = await admin.auth.admin.updateUserById(userId, {
      password,
    });
    if (passwordError) {
      return json({ error: 'Unable to restore the member password.' }, 400);
    }
  }

  await admin.auth.admin.updateUserById(userId, { ban_duration: 'none' });

  return json({
    member: {
      id: memberId,
      household_id: householdId,
      user_id: userId,
      role: 'member',
      display_name: displayName,
      email,
      attached_existing_account: !createdNewUser,
    },
  });
}

async function resetMemberPassword(
  admin: AdminClient,
  householdId: string,
  body: RequestBody,
) {
  const member = await loadMember(admin, householdId, body.member_id);
  if (!member) {
    return json({ error: 'Member not found.' }, 404);
  }
  const password = body.password ?? '';
  if (password.length < 8) {
    return json({ error: 'Password must be at least 8 characters.' }, 400);
  }
  const { error } = await admin.auth.admin.updateUserById(member.user_id, {
    password,
  });
  if (error) {
    return json({ error: 'Unable to reset the member password.' }, 400);
  }
  return json({ ok: true });
}

async function updateMember(
  admin: AdminClient,
  householdId: string,
  body: RequestBody,
) {
  const member = await loadMember(admin, householdId, body.member_id);
  if (!member) {
    return json({ error: 'Member not found.' }, 404);
  }
  const displayName = body.display_name?.trim();
  if (!displayName) {
    return json({ error: 'Name is required.' }, 400);
  }
  const { error } = await admin
    .from('household_members')
    .update({ display_name: displayName, updated_at: new Date().toISOString() })
    .eq('id', member.id);
  if (error) {
    return json({ error: 'Unable to update the member.' }, 400);
  }
  return json({ ok: true });
}

async function removeMember(
  admin: AdminClient,
  householdId: string,
  body: RequestBody,
) {
  const member = await loadMember(admin, householdId, body.member_id);
  if (!member) {
    return json({ error: 'Member not found.' }, 404);
  }
  const now = new Date().toISOString();
  const { error } = await admin
    .from('household_members')
    .update({ deleted_at: now, updated_at: now })
    .eq('id', member.id);
  if (error) {
    return json({ error: 'Unable to remove the member.' }, 400);
  }

  const stillActive =
    (await userOwnsHousehold(admin, member.user_id)) ||
    (await userHasOtherActiveMembership(admin, member.user_id, householdId));
  if (!stillActive) {
    await admin.auth.admin.updateUserById(member.user_id, {
      ban_duration: '876000h',
    });
  }
  return json({ ok: true });
}

async function loadMember(
  admin: AdminClient,
  householdId: string,
  memberId?: string,
) {
  if (!memberId) {
    return null;
  }
  const { data } = await admin
    .from('household_members')
    .select('id, user_id, role, deleted_at')
    .eq('id', memberId)
    .eq('household_id', householdId)
    .maybeSingle();
  if (!data || data.deleted_at || data.role != 'member') {
    return null;
  }
  return data as { id: string; user_id: string; role: string };
}

async function findUserByEmail(admin: AdminClient, email: string) {
  let page = 1;
  while (page <= 20) {
    const { data, error } = await admin.auth.admin.listUsers({
      page,
      perPage: 200,
    });
    if (error) {
      return null;
    }
    const match = data.users.find(
      (user) => (user.email ?? '').toLowerCase() === email,
    );
    if (match) {
      return match;
    }
    if (data.users.length < 200) {
      return null;
    }
    page += 1;
  }
  return null;
}

async function userOwnsHousehold(admin: AdminClient, userId: string) {
  const { data } = await admin
    .from('households')
    .select('id')
    .eq('owner_id', userId)
    .is('deleted_at', null)
    .limit(1);
  return (data ?? []).length > 0;
}

async function userHasOtherActiveMembership(
  admin: AdminClient,
  userId: string,
  householdId: string,
) {
  const { data } = await admin
    .from('household_members')
    .select('id, household_id')
    .eq('user_id', userId)
    .is('deleted_at', null);
  return (data ?? []).some((row) => row.household_id !== householdId);
}

function json(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}
