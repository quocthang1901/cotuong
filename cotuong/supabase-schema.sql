-- Kỳ Đài: schema + quyền truy cập cho phòng cờ tướng online
-- Chạy toàn bộ file này trong Supabase Dashboard > SQL Editor > New query.

create table if not exists public.xiangqi_rooms (
  code text primary key check (code ~ '^[A-Z0-9]{5}$'),
  red uuid references auth.users(id) on delete set null,
  black uuid references auth.users(id) on delete set null,
  rn text,
  bn text,
  moves jsonb not null default '[]'::jsonb,
  over jsonb,
  offer text check (offer is null or offer in ('r','b')),
  red_ready boolean not null default false,
  black_ready boolean not null default false,
  red_seen bigint,
  black_seen bigint,
  rematch_code text,
  turn_started bigint not null default ((extract(epoch from clock_timestamp()) * 1000)::bigint),
  created bigint not null default ((extract(epoch from now()) * 1000)::bigint),
  constraint different_players check (red is null or black is null or red <> black)
);

alter table public.xiangqi_rooms
  add column if not exists turn_started bigint not null
  default ((extract(epoch from clock_timestamp()) * 1000)::bigint);
alter table public.xiangqi_rooms
  add column if not exists red_ready boolean not null default false;
alter table public.xiangqi_rooms
  add column if not exists black_ready boolean not null default false;
alter table public.xiangqi_rooms
  add column if not exists red_seen bigint;
alter table public.xiangqi_rooms
  add column if not exists black_seen bigint;
alter table public.xiangqi_rooms
  add column if not exists rematch_code text;
update public.xiangqi_rooms
set red_seen = coalesce(red_seen, (extract(epoch from clock_timestamp()) * 1000)::bigint),
    black_seen = coalesce(black_seen, (extract(epoch from clock_timestamp()) * 1000)::bigint)
where red_ready and black_ready;

create table if not exists public.xiangqi_room_chat (
  id bigint generated always as identity primary key,
  code text not null references public.xiangqi_rooms(code) on delete cascade,
  player uuid not null references auth.users(id) on delete cascade,
  player_name text not null,
  body text not null,
  created bigint not null default ((extract(epoch from clock_timestamp()) * 1000)::bigint),
  constraint xiangqi_room_chat_body_check check (char_length(btrim(body)) between 1 and 280)
);
alter table public.xiangqi_room_chat drop constraint if exists xiangqi_room_chat_body_check;
alter table public.xiangqi_room_chat
  add constraint xiangqi_room_chat_body_check
  check (char_length(btrim(body)) between 1 and 280);
create index if not exists xiangqi_room_chat_code_id_idx on public.xiangqi_room_chat (code, id desc);
alter table public.xiangqi_room_chat enable row level security;
drop policy if exists "room participants can read chat" on public.xiangqi_room_chat;
create policy "room participants can read chat" on public.xiangqi_room_chat
for select to authenticated using (
  exists (
    select 1 from public.xiangqi_rooms r
    where r.code = xiangqi_room_chat.code
      and (auth.uid() = r.red or auth.uid() = r.black)
  )
);
grant select on public.xiangqi_room_chat to authenticated;
revoke insert, update, delete on public.xiangqi_room_chat from authenticated, anon, public;

create index if not exists xiangqi_rooms_created_idx on public.xiangqi_rooms (created desc);
alter table public.xiangqi_rooms enable row level security;

create or replace function public.set_xiangqi_turn_started()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    new.turn_started := (extract(epoch from clock_timestamp()) * 1000)::bigint;
  elsif new.red_ready and new.black_ready
     and (new.moves is distinct from old.moves
          or old.red_ready is distinct from true
          or old.black_ready is distinct from true) then
    new.turn_started := (extract(epoch from clock_timestamp()) * 1000)::bigint;
  else
    new.turn_started := old.turn_started;
  end if;
  return new;
end;
$$;

drop trigger if exists xiangqi_rooms_set_turn_started on public.xiangqi_rooms;
create trigger xiangqi_rooms_set_turn_started
before insert or update on public.xiangqi_rooms
for each row execute function public.set_xiangqi_turn_started();

create or replace function public.xiangqi_between_count(p_board text[], p_from integer, p_to integer)
returns integer
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_fr integer := p_from / 9;
  v_fc integer := mod(p_from, 9);
  v_tr integer := p_to / 9;
  v_tc integer := mod(p_to, 9);
  v_dr integer;
  v_dc integer;
  v_r integer;
  v_c integer;
  v_step_r integer;
  v_step_c integer;
  v_count integer := 0;
begin
  if v_fr <> v_tr and v_fc <> v_tc then return -1; end if;
  v_dr := v_tr - v_fr;
  v_dc := v_tc - v_fc;
  v_step_r := case when v_dr > 0 then 1 when v_dr < 0 then -1 else 0 end;
  v_step_c := case when v_dc > 0 then 1 when v_dc < 0 then -1 else 0 end;
  v_r := v_fr + v_step_r;
  v_c := v_fc + v_step_c;
  while v_r <> v_tr or v_c <> v_tc loop
    if coalesce(p_board[v_r * 9 + v_c + 1], '') <> '' then v_count := v_count + 1; end if;
    v_r := v_r + v_step_r;
    v_c := v_c + v_step_c;
  end loop;
  return v_count;
end;
$$;

create or replace function public.xiangqi_in_check(p_board text[], p_red boolean)
returns boolean
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_king integer := -1;
  v_i integer;
  v_fr integer;
  v_fc integer;
  v_tr integer;
  v_tc integer;
  v_dr integer;
  v_dc integer;
  v_piece text;
  v_type text;
  v_attacker_red boolean;
  v_attacks boolean;
  v_leg integer;
  v_eye integer;
  v_between integer;
begin
  if coalesce(array_length(p_board, 1), 0) <> 90 then return true; end if;
  for v_i in 0..89 loop
    if p_board[v_i + 1] = (case when p_red then 'K' else 'k' end) then
      v_king := v_i;
      exit;
    end if;
  end loop;
  if v_king < 0 then return true; end if;
  v_tr := v_king / 9;
  v_tc := mod(v_king, 9);

  for v_i in 0..89 loop
    v_piece := coalesce(p_board[v_i + 1], '');
    if v_piece = '' then continue; end if;
    v_attacker_red := v_piece = upper(v_piece);
    if v_attacker_red = p_red then continue; end if;
    v_type := lower(v_piece);
    v_fr := v_i / 9;
    v_fc := mod(v_i, 9);
    v_dr := v_tr - v_fr;
    v_dc := v_tc - v_fc;
    v_attacks := false;

    if v_type in ('r', 'c') and ((v_dr = 0 and v_dc <> 0) or (v_dc = 0 and v_dr <> 0)) then
      v_between := public.xiangqi_between_count(p_board, v_i, v_king);
      v_attacks := (v_type = 'r' and v_between = 0) or (v_type = 'c' and v_between = 1);
    elsif v_type = 'k' then
      if v_dc = 0 and v_dr <> 0 then
        v_attacks := public.xiangqi_between_count(p_board, v_i, v_king) = 0;
      elsif abs(v_dr) + abs(v_dc) = 1
         and v_tc between 3 and 5
         and ((v_attacker_red and v_tr between 7 and 9) or (not v_attacker_red and v_tr between 0 and 2)) then
        v_attacks := true;
      end if;
    elsif v_type = 'a' then
      v_attacks := abs(v_dr) = 1 and abs(v_dc) = 1
        and v_tc between 3 and 5
        and ((v_attacker_red and v_tr between 7 and 9) or (not v_attacker_red and v_tr between 0 and 2));
    elsif v_type = 'b' then
      if abs(v_dr) = 2 and abs(v_dc) = 2
         and ((v_attacker_red and v_tr >= 5) or (not v_attacker_red and v_tr <= 4)) then
        v_eye := (v_fr + v_dr / 2) * 9 + v_fc + v_dc / 2 + 1;
        v_attacks := coalesce(p_board[v_eye], '') = '';
      end if;
    elsif v_type = 'n' then
      if (abs(v_dr) = 2 and abs(v_dc) = 1) or (abs(v_dr) = 1 and abs(v_dc) = 2) then
        if abs(v_dr) = 2 then
          v_leg := (v_fr + case when v_dr > 0 then 1 else -1 end) * 9 + v_fc + 1;
        else
          v_leg := v_fr * 9 + v_fc + case when v_dc > 0 then 2 else 0 end;
        end if;
        v_attacks := coalesce(p_board[v_leg], '') = '';
      end if;
    elsif v_type = 'p' then
      if (v_attacker_red and v_dr = -1 and v_dc = 0)
         or (not v_attacker_red and v_dr = 1 and v_dc = 0)
         or (v_dr = 0 and abs(v_dc) = 1 and ((v_attacker_red and v_fr <= 4) or (not v_attacker_red and v_fr >= 5))) then
        v_attacks := true;
      end if;
    end if;
    if v_attacks then return true; end if;
  end loop;
  return false;
end;
$$;

create or replace function public.xiangqi_move_is_legal(p_board text[], p_move integer, p_red boolean)
returns boolean
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_from integer;
  v_to integer;
  v_fr integer;
  v_fc integer;
  v_tr integer;
  v_tc integer;
  v_dr integer;
  v_dc integer;
  v_piece text;
  v_type text;
  v_target text;
  v_board text[];
  v_leg integer;
  v_eye integer;
  v_between integer;
  v_valid boolean := false;
begin
  if p_move < 0 or p_move > 8989 or coalesce(array_length(p_board, 1), 0) <> 90 then return false; end if;
  v_from := p_move / 100;
  v_to := mod(p_move, 100);
  if v_from > 89 or v_to > 89 or v_from = v_to then return false; end if;
  v_piece := coalesce(p_board[v_from + 1], '');
  v_target := coalesce(p_board[v_to + 1], '');
  if v_piece = '' or (v_piece = upper(v_piece)) is distinct from p_red then return false; end if;
  if v_target <> '' and (v_target = upper(v_target)) = p_red then return false; end if;
  if v_target = (case when p_red then 'k' else 'K' end) then return false; end if;

  v_fr := v_from / 9;
  v_fc := mod(v_from, 9);
  v_tr := v_to / 9;
  v_tc := mod(v_to, 9);
  v_dr := v_tr - v_fr;
  v_dc := v_tc - v_fc;
  v_type := lower(v_piece);

  if v_type = 'k' then
    v_valid := abs(v_dr) + abs(v_dc) = 1 and v_tc between 3 and 5
      and ((p_red and v_tr between 7 and 9) or (not p_red and v_tr between 0 and 2));
  elsif v_type = 'a' then
    v_valid := abs(v_dr) = 1 and abs(v_dc) = 1 and v_tc between 3 and 5
      and ((p_red and v_tr between 7 and 9) or (not p_red and v_tr between 0 and 2));
  elsif v_type = 'b' then
    if abs(v_dr) = 2 and abs(v_dc) = 2
       and ((p_red and v_tr >= 5) or (not p_red and v_tr <= 4)) then
      v_eye := (v_fr + v_dr / 2) * 9 + v_fc + v_dc / 2 + 1;
      v_valid := coalesce(p_board[v_eye], '') = '';
    end if;
  elsif v_type = 'n' then
    if (abs(v_dr) = 2 and abs(v_dc) = 1) or (abs(v_dr) = 1 and abs(v_dc) = 2) then
      if abs(v_dr) = 2 then
        v_leg := (v_fr + case when v_dr > 0 then 1 else -1 end) * 9 + v_fc + 1;
      else
        v_leg := v_fr * 9 + v_fc + case when v_dc > 0 then 2 else 0 end;
      end if;
      v_valid := coalesce(p_board[v_leg], '') = '';
    end if;
  elsif v_type in ('r', 'c') and ((v_dr = 0 and v_dc <> 0) or (v_dc = 0 and v_dr <> 0)) then
    v_between := public.xiangqi_between_count(p_board, v_from, v_to);
    v_valid := (v_type = 'r' and v_between = 0) or
      (v_type = 'c' and ((v_target = '' and v_between = 0) or (v_target <> '' and v_between = 1)));
  elsif v_type = 'p' then
    v_valid := (p_red and v_dr = -1 and v_dc = 0) or
      (not p_red and v_dr = 1 and v_dc = 0) or
      (v_dr = 0 and abs(v_dc) = 1 and ((p_red and v_fr <= 4) or (not p_red and v_fr >= 5)));
  end if;
  if not v_valid then return false; end if;

  v_board := p_board;
  v_board[v_to + 1] := v_piece;
  v_board[v_from + 1] := '';
  return not public.xiangqi_in_check(v_board, p_red);
end;
$$;

create or replace function public.xiangqi_history_is_legal(p_moves jsonb)
returns boolean
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_board text[] := array_fill(''::text, array[90]);
  v_ply integer;
  v_len integer;
  v_move integer;
  v_from integer;
  v_to integer;
  v_red boolean := true;
begin
  if jsonb_typeof(p_moves) is distinct from 'array' then return false; end if;
  v_len := jsonb_array_length(p_moves);
  if v_len > 600 then return false; end if;

  for v_ply in 0..8 loop
    v_board[v_ply + 1] := substr('rnbakabnr', v_ply + 1, 1);
    v_board[82 + v_ply] := substr('RNBAKABNR', v_ply + 1, 1);
  end loop;
  v_board[20] := 'c'; v_board[26] := 'c';
  v_board[65] := 'C'; v_board[71] := 'C';
  v_board[28] := 'p'; v_board[30] := 'p'; v_board[32] := 'p'; v_board[34] := 'p'; v_board[36] := 'p';
  v_board[55] := 'P'; v_board[57] := 'P'; v_board[59] := 'P'; v_board[61] := 'P'; v_board[63] := 'P';

  for v_ply in 0..(v_len - 1) loop
    if jsonb_typeof(p_moves -> v_ply) is distinct from 'number'
       or (p_moves ->> v_ply) !~ '^-?[0-9]+$' then return false; end if;
    v_move := (p_moves ->> v_ply)::integer;
    if not public.xiangqi_move_is_legal(v_board, v_move, v_red) then return false; end if;
    v_from := v_move / 100;
    v_to := mod(v_move, 100);
    v_board[v_to + 1] := v_board[v_from + 1];
    v_board[v_from + 1] := '';
    v_red := not v_red;
  end loop;
  return true;
end;
$$;

create or replace function public.xiangqi_chase_cycle(p_moves jsonb, p_start integer, p_end integer)
returns jsonb
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_board text[] := array_fill(''::text, array[90]);
  v_ids integer[] := array_fill(0, array[90]);
  v_red_targets integer[];
  v_black_targets integer[];
  v_targets integer[];
  v_red_moves integer := 0;
  v_black_moves integer := 0;
  v_i integer;
  v_from integer;
  v_to integer;
  v_target integer;
  v_move integer;
  v_red boolean;
begin
  for v_i in 0..8 loop
    v_board[v_i + 1] := substr('rnbakabnr', v_i + 1, 1);
    v_board[82 + v_i] := substr('RNBAKABNR', v_i + 1, 1);
  end loop;
  v_board[20] := 'c'; v_board[26] := 'c';
  v_board[65] := 'C'; v_board[71] := 'C';
  v_board[28] := 'p'; v_board[30] := 'p'; v_board[32] := 'p'; v_board[34] := 'p'; v_board[36] := 'p';
  v_board[55] := 'P'; v_board[57] := 'P'; v_board[59] := 'P'; v_board[61] := 'P'; v_board[63] := 'P';
  for v_i in 1..90 loop
    if v_board[v_i] <> '' then v_ids[v_i] := v_i; end if;
  end loop;

  if p_start > 1 then
    for v_i in 1..(p_start - 1) loop
      v_move := (p_moves ->> (v_i - 1))::integer;
      v_from := v_move / 100;
      v_to := mod(v_move, 100);
      v_board[v_to + 1] := v_board[v_from + 1];
      v_board[v_from + 1] := '';
      v_ids[v_to + 1] := v_ids[v_from + 1];
      v_ids[v_from + 1] := 0;
    end loop;
  end if;

  if p_start < p_end then
    for v_i in p_start..(p_end - 1) loop
      v_move := (p_moves ->> (v_i - 1))::integer;
      v_from := v_move / 100;
      v_to := mod(v_move, 100);
      v_red := mod(v_i, 2) = 1;
      v_board[v_to + 1] := v_board[v_from + 1];
      v_board[v_from + 1] := '';
      v_ids[v_to + 1] := v_ids[v_from + 1];
      v_ids[v_from + 1] := 0;
      v_targets := array[]::integer[];

      for v_target in 0..89 loop
        if coalesce(v_board[v_target + 1], '') = ''
           or (v_board[v_target + 1] = upper(v_board[v_target + 1])) = v_red
           or lower(v_board[v_target + 1]) = 'k' then
          continue;
        end if;
        if public.xiangqi_move_is_legal(v_board, v_to * 100 + v_target, v_red) then
          v_targets := array_append(v_targets, v_ids[v_target + 1]);
        end if;
      end loop;

      if v_red then
        v_red_moves := v_red_moves + 1;
        if v_red_targets is null then
          v_red_targets := v_targets;
        else
          select coalesce(array_agg(target_id), array[]::integer[])
          into v_red_targets
          from unnest(v_red_targets) as targets(target_id)
          where target_id = any(v_targets);
        end if;
      else
        v_black_moves := v_black_moves + 1;
        if v_black_targets is null then
          v_black_targets := v_targets;
        else
          select coalesce(array_agg(target_id), array[]::integer[])
          into v_black_targets
          from unnest(v_black_targets) as targets(target_id)
          where target_id = any(v_targets);
        end if;
      end if;
    end loop;
  end if;

  return jsonb_build_object(
    'red', v_red_moves > 0 and coalesce(cardinality(v_red_targets), 0) > 0,
    'black', v_black_moves > 0 and coalesce(cardinality(v_black_targets), 0) > 0
  );
end;
$$;

create or replace function public.xiangqi_history_result(p_moves jsonb)
returns jsonb
language plpgsql
immutable
security definer
set search_path = public
as $$
declare
  v_board text[] := array_fill(''::text, array[90]);
  v_positions text[] := array[]::text[];
  v_checks boolean[] := array[]::boolean[];
  v_occurrences integer[] := array[]::integer[];
  v_len integer;
  v_i integer;
  v_move integer;
  v_from integer;
  v_to integer;
  v_red boolean := true;
  v_since integer := 0;
  v_start integer;
  v_end integer;
  v_red_count integer := 0;
  v_black_count integer := 0;
  v_red_checks boolean := true;
  v_black_checks boolean := true;
  v_chases jsonb;
  v_has_move boolean := false;
  v_position text;
begin
  if not public.xiangqi_history_is_legal(p_moves) then return null; end if;
  v_len := jsonb_array_length(p_moves);

  for v_i in 0..8 loop
    v_board[v_i + 1] := substr('rnbakabnr', v_i + 1, 1);
    v_board[82 + v_i] := substr('RNBAKABNR', v_i + 1, 1);
  end loop;
  v_board[20] := 'c'; v_board[26] := 'c';
  v_board[65] := 'C'; v_board[71] := 'C';
  v_board[28] := 'p'; v_board[30] := 'p'; v_board[32] := 'p'; v_board[34] := 'p'; v_board[36] := 'p';
  v_board[55] := 'P'; v_board[57] := 'P'; v_board[59] := 'P'; v_board[61] := 'P'; v_board[63] := 'P';

  v_position := array_to_string(v_board, ',') || ':r';
  v_positions := array_append(v_positions, v_position);
  for v_i in 0..(v_len - 1) loop
    v_move := (p_moves ->> v_i)::integer;
    v_from := v_move / 100;
    v_to := mod(v_move, 100);
    if coalesce(v_board[v_to + 1], '') <> '' then v_since := 0; else v_since := v_since + 1; end if;
    v_board[v_to + 1] := v_board[v_from + 1];
    v_board[v_from + 1] := '';
    v_red := not v_red;
    v_checks := array_append(v_checks, public.xiangqi_in_check(v_board, v_red));
    v_position := array_to_string(v_board, ',') || (case when v_red then ':r' else ':b' end);
    v_positions := array_append(v_positions, v_position);
  end loop;

  for v_from in 0..89 loop
    if coalesce(v_board[v_from + 1], '') = ''
       or (v_board[v_from + 1] = upper(v_board[v_from + 1])) is distinct from v_red then
      continue;
    end if;
    for v_to in 0..89 loop
      if public.xiangqi_move_is_legal(v_board, v_from * 100 + v_to, v_red) then
        v_has_move := true;
        exit;
      end if;
    end loop;
    if v_has_move then exit; end if;
  end loop;
  if not v_has_move then
    return jsonb_build_object(
      'w', not v_red,
      'why', case when public.xiangqi_in_check(v_board, v_red) then 'Chiếu bí' else 'Hết nước đi (bí cờ)' end
    );
  end if;

  v_position := v_positions[array_length(v_positions, 1)];
  for v_i in 1..array_length(v_positions, 1) loop
    if v_positions[v_i] = v_position then v_occurrences := array_append(v_occurrences, v_i); end if;
  end loop;
  if coalesce(array_length(v_occurrences, 1), 0) >= 3 then
    v_start := v_occurrences[array_length(v_occurrences, 1) - 2];
    v_end := v_occurrences[array_length(v_occurrences, 1)];
    for v_i in v_start..(v_end - 1) loop
      if mod(v_i, 2) = 1 then
        v_red_count := v_red_count + 1;
        if not v_checks[v_i] then v_red_checks := false; end if;
      else
        v_black_count := v_black_count + 1;
        if not v_checks[v_i] then v_black_checks := false; end if;
      end if;
    end loop;
    v_red_checks := v_red_checks and v_red_count > 0;
    v_black_checks := v_black_checks and v_black_count > 0;
    if v_red_checks and not v_black_checks then
      return jsonb_build_object('w', false, 'why', 'Đỏ thua do chiếu liên tục');
    elsif v_black_checks and not v_red_checks then
      return jsonb_build_object('w', true, 'why', 'Đen thua do chiếu liên tục');
    end if;
    if v_red_checks and v_black_checks then
      return jsonb_build_object('w', null, 'why', 'Hòa do hai bên chiếu liên tục');
    end if;
    v_chases := public.xiangqi_chase_cycle(p_moves, v_start, v_end);
    if (v_chases ->> 'red')::boolean and not (v_chases ->> 'black')::boolean then
      return jsonb_build_object('w', false, 'why', 'Đỏ thua do đuổi bắt liên tục');
    elsif (v_chases ->> 'black')::boolean and not (v_chases ->> 'red')::boolean then
      return jsonb_build_object('w', true, 'why', 'Đen thua do đuổi bắt liên tục');
    end if;
    return jsonb_build_object('w', null, 'why', 'Hòa do lặp thế 3 lần');
  end if;
  if v_since >= 120 then
    return jsonb_build_object('w', null, 'why', 'Hòa do 120 nước không ăn quân');
  end if;
  return null;
end;
$$;

-- Keep expensive move-generation helpers private to the server-side RPCs and triggers.
revoke all on function public.xiangqi_between_count(text[], integer, integer) from public, anon, authenticated;
revoke all on function public.xiangqi_in_check(text[], boolean) from public, anon, authenticated;
revoke all on function public.xiangqi_move_is_legal(text[], integer, boolean) from public, anon, authenticated;
revoke all on function public.xiangqi_history_is_legal(jsonb) from public, anon, authenticated;
revoke all on function public.xiangqi_chase_cycle(jsonb, integer, integer) from public, anon, authenticated;
revoke all on function public.xiangqi_history_result(jsonb) from public, anon, authenticated;

create or replace function public.guard_xiangqi_room_updates()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ply integer;
  v_move integer;
  v_from integer;
  v_to integer;
  v_expected_result jsonb;
  v_reason text;
  v_room_reset boolean;
begin
  -- Allow reset only when the authenticated occupant leaves or fills an empty seat.
  v_room_reset := auth.uid() is not null
    and new.moves = '[]'::jsonb
    and new.over is null
    and new.offer is null
    and not new.red_ready
    and not new.black_ready
    and (
      (old.red is not distinct from auth.uid() and new.red is null and new.rn is null)
      or (old.black is not distinct from auth.uid() and new.black is null and new.bn is null)
      or (old.red is null and new.red is not distinct from auth.uid())
      or (old.black is null and new.black is not distinct from auth.uid())
    );

  if new.moves is distinct from old.moves and not v_room_reset then
    if auth.uid() is null then raise exception 'Bạn cần đăng nhập để đi cờ.'; end if;
    if jsonb_typeof(new.moves) is distinct from 'array' then
      raise exception 'Lịch sử nước đi phải là một danh sách.';
    end if;
    if jsonb_array_length(new.moves) <> jsonb_array_length(old.moves) + 1 then
      raise exception 'Mỗi lần chỉ được thêm đúng một nước đi.';
    end if;

    v_ply := jsonb_array_length(old.moves);
    if new.moves - v_ply <> old.moves then
      raise exception 'Không được sửa các nước đi trước đó.';
    end if;
    if not public.xiangqi_history_is_legal(new.moves) then
      raise exception 'Lịch sử chứa nước đi không hợp lệ.';
    end if;
    v_expected_result := public.xiangqi_history_result(new.moves);
    if v_expected_result is not null then
      if new.over is not null and new.over <> v_expected_result then
        raise exception 'Kết quả không khớp với thế cờ.';
      end if;
      new.over := v_expected_result;
    end if;
    if old.over is not null or not old.red_ready or not old.black_ready then
      raise exception 'Ván đấu chưa bắt đầu hoặc đã kết thúc.';
    end if;
    if auth.uid() is distinct from (case when v_ply % 2 = 0 then old.red else old.black end) then
      raise exception 'Chưa đến lượt của bạn.';
    end if;
    if old.turn_started + 60000 <= (extract(epoch from clock_timestamp()) * 1000)::bigint then
      raise exception 'Đã hết thời gian lượt đi.';
    end if;
    if jsonb_typeof(new.moves -> v_ply) is distinct from 'number'
       or (new.moves ->> v_ply) !~ '^-?[0-9]+$' then
      raise exception 'Nước đi không hợp lệ.';
    end if;

    v_move := (new.moves ->> v_ply)::integer;
    v_from := v_move / 100;
    v_to := mod(v_move, 100);
    if v_move < 0 or v_move > 8989 or v_from > 89 or v_to > 89 or v_from = v_to then
      raise exception 'Nước đi không hợp lệ.';
    end if;
  end if;

  if new.over is distinct from old.over and not v_room_reset then
    if new.over is null or old.over is not null or jsonb_typeof(new.over) is distinct from 'object' then
      raise exception 'Không thể sửa hoặc xóa kết quả ván đấu.';
    end if;
    v_expected_result := public.xiangqi_history_result(new.moves);
    if v_expected_result is not null then
      if new.over <> v_expected_result then raise exception 'Kết quả không khớp với thế cờ.'; end if;
    else
      if old.red is null or old.black is null or not old.red_ready or not old.black_ready then
        raise exception 'Ván đấu chưa bắt đầu.';
      end if;
      v_reason := new.over ->> 'why';
      v_ply := jsonb_array_length(old.moves);
      if v_reason = 'Hết thời gian' then
        if old.turn_started + 60000 > (extract(epoch from clock_timestamp()) * 1000)::bigint then
          raise exception 'Chưa hết thời gian lượt đi.';
        end if;
        v_expected_result := jsonb_build_object('w', v_ply % 2 = 1, 'why', 'Hết thời gian');
      elsif v_reason in ('Đỏ đầu hàng', 'Đen đầu hàng') then
        if (v_reason = 'Đỏ đầu hàng' and auth.uid() = old.red)
           or (v_reason = 'Đen đầu hàng' and auth.uid() = old.black) then
          v_expected_result := jsonb_build_object('w', v_reason = 'Đen đầu hàng', 'why', v_reason);
        end if;
      elsif v_reason = 'Hòa theo thỏa thuận' then
        if old.offer is not null
           and auth.uid() is distinct from (case when old.offer = 'r' then old.red else old.black end) then
          v_expected_result := jsonb_build_object('w', null, 'why', v_reason);
        end if;
      elsif v_reason in ('Đối thủ rời bàn', 'Đối thủ mất kết nối') then
        if auth.uid() = old.red then
          v_expected_result := jsonb_build_object('w', false, 'why', v_reason);
        elsif auth.uid() = old.black then
          v_expected_result := jsonb_build_object('w', true, 'why', v_reason);
        end if;
      end if;
      if v_expected_result is null or new.over <> v_expected_result then
        raise exception 'Kết quả ván đấu không hợp lệ.';
      end if;
    end if;
  end if;

  if new.offer is distinct from old.offer and new.offer is not null then
    if auth.uid() is distinct from (case when new.offer = 'r' then old.red else old.black end) then
      raise exception 'Chỉ người xin hòa mới được đặt lời xin hòa.';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists xiangqi_rooms_guard_updates on public.xiangqi_rooms;
create trigger xiangqi_rooms_guard_updates
before update on public.xiangqi_rooms
for each row execute function public.guard_xiangqi_room_updates();

create or replace function public.finish_xiangqi_room(p_code text, p_action text)
returns setof public.xiangqi_rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room public.xiangqi_rooms%rowtype;
  v_result jsonb;
  v_ply integer;
  v_reason text;
begin
  if auth.uid() is null then raise exception 'Bạn cần đăng nhập để kết thúc ván.'; end if;
  select * into v_room from public.xiangqi_rooms
  where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Không tìm thấy phòng.'; end if;
  if auth.uid() is distinct from v_room.red and auth.uid() is distinct from v_room.black then
    raise exception 'Bạn không thuộc phòng này.';
  end if;
  if v_room.over is not null then raise exception 'Ván đấu đã kết thúc.'; end if;
  if v_room.red is null or v_room.black is null or not v_room.red_ready or not v_room.black_ready then
    raise exception 'Ván đấu chưa bắt đầu.';
  end if;

  v_result := public.xiangqi_history_result(v_room.moves);
  if v_result is null then
    v_ply := jsonb_array_length(v_room.moves);
    if p_action = 'resign' then
      v_reason := case when auth.uid() = v_room.red then 'Đỏ đầu hàng' else 'Đen đầu hàng' end;
      v_result := jsonb_build_object('w', auth.uid() = v_room.black, 'why', v_reason);
    elsif p_action = 'timeout' then
      if v_room.turn_started + 60000 > (extract(epoch from clock_timestamp()) * 1000)::bigint then
        raise exception 'Chưa hết thời gian lượt đi.';
      end if;
      v_result := jsonb_build_object('w', v_ply % 2 = 1, 'why', 'Hết thời gian');
    elsif p_action = 'agree' then
      if v_room.offer is null
         or auth.uid() is not distinct from (case when v_room.offer = 'r' then v_room.red else v_room.black end) then
        raise exception 'Không có lời xin hòa đang chờ bạn đồng ý.';
      end if;
      v_result := jsonb_build_object('w', null, 'why', 'Hòa theo thỏa thuận');
    else
      raise exception 'Loại kết thúc ván không hợp lệ.';
    end if;
  end if;

  update public.xiangqi_rooms set over = v_result
  where code = v_room.code returning * into v_room;
  return next v_room;
end;
$$;

revoke all on function public.finish_xiangqi_room(text, text) from public;
grant execute on function public.finish_xiangqi_room(text, text) to authenticated;

drop policy if exists "room participants can read lobby" on public.xiangqi_rooms;
create policy "room participants can read lobby" on public.xiangqi_rooms
for select to authenticated using (
  auth.uid() is not null and (auth.uid() = red or auth.uid() = black)
);

drop policy if exists "signed-in players can create their room" on public.xiangqi_rooms;
create policy "signed-in players can create their room" on public.xiangqi_rooms
for insert to authenticated with check (
  auth.uid() is not null
  and (red = auth.uid() or black = auth.uid())
  and moves = '[]'::jsonb
  and over is null
  and offer is null
  and not red_ready
  and not black_ready
  and red_seen is null
  and black_seen is null
  and rematch_code is null
);

drop policy if exists "only room players can update room" on public.xiangqi_rooms;
create policy "only room players can update room" on public.xiangqi_rooms
for update to authenticated using (auth.uid() = red or auth.uid() = black)
with check (auth.uid() = red or auth.uid() = black);

grant select, insert on public.xiangqi_rooms to authenticated;
revoke update on public.xiangqi_rooms from authenticated, anon, public;
revoke update (over, red_seen, black_seen, rematch_code) on public.xiangqi_rooms from authenticated, anon, public;
grant update (moves, offer) on public.xiangqi_rooms to authenticated;

create or replace function public.list_xiangqi_lobby()
returns table (code text, rn text, bn text, created bigint, is_mine boolean)
language sql
stable
security definer
set search_path = public
as $$
  select r.code, r.rn, r.bn, r.created,
         coalesce(r.red = auth.uid() or r.black = auth.uid(), false) as is_mine
  from public.xiangqi_rooms r
  where r.over is null
    and r.created >= (extract(epoch from now()) * 1000)::bigint - 1800000
    and (r.red is null or r.black is null)
    and jsonb_array_length(r.moves) = 0
  order by r.created desc
  limit 30;
$$;

revoke all on function public.list_xiangqi_lobby() from public;
grant execute on function public.list_xiangqi_lobby() to authenticated;

-- Ghép người chơi vào ghế còn trống theo cơ chế khóa hàng, tránh hai người
-- cùng chiếm một ghế khi bấm tham gia gần như đồng thời.
create or replace function public.join_xiangqi_room(p_code text, p_name text)
returns setof public.xiangqi_rooms
language plpgsql security definer set search_path = public
as $$
declare
  v_room public.xiangqi_rooms%rowtype;
  v_name text;
begin
  if auth.uid() is null then raise exception 'Bạn cần đăng nhập để vào phòng.'; end if;
  v_name := left(trim(coalesce(p_name, 'Người chơi')), 16);
  if v_name = '' then v_name := 'Người chơi'; end if;

  select * into v_room from public.xiangqi_rooms
  where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Không tìm thấy phòng.'; end if;

  if v_room.red = auth.uid() or v_room.black = auth.uid() then
    return next v_room; return;
  elsif v_room.red is null then
    delete from public.xiangqi_room_chat where code = v_room.code;
    update public.xiangqi_rooms
    set red = auth.uid(), rn = v_name, moves = '[]'::jsonb, over = null, offer = null,
        red_ready = false, black_ready = false, red_seen = null, black_seen = null,
        rematch_code = null
    where code = v_room.code returning * into v_room;
  elsif v_room.black is null then
    delete from public.xiangqi_room_chat where code = v_room.code;
    update public.xiangqi_rooms
    set black = auth.uid(), bn = v_name, moves = '[]'::jsonb, over = null, offer = null,
        red_ready = false, black_ready = false, red_seen = null, black_seen = null,
        rematch_code = null
    where code = v_room.code returning * into v_room;
  else
    raise exception 'Phòng đã đủ hai người.';
  end if;
  return next v_room;
end;
$$;

revoke all on function public.join_xiangqi_room(text, text) from public;
grant execute on function public.join_xiangqi_room(text, text) to authenticated;

create or replace function public.ready_xiangqi_room(p_code text)
returns setof public.xiangqi_rooms
language plpgsql security definer set search_path = public
as $$
declare
  v_room public.xiangqi_rooms%rowtype;
begin
  if auth.uid() is null then raise exception 'Bạn cần đăng nhập để sẵn sàng.'; end if;

  select * into v_room from public.xiangqi_rooms
  where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Không tìm thấy phòng.'; end if;
  if v_room.red is distinct from auth.uid()
     and v_room.black is distinct from auth.uid() then
    raise exception 'Bạn không thuộc phòng này.';
  end if;
  if v_room.red is null or v_room.black is null then
    raise exception 'Đang chờ người chơi thứ hai.';
  end if;
  if v_room.over is not null then raise exception 'Ván đấu đã kết thúc.'; end if;

  if v_room.red = auth.uid() and not v_room.red_ready then
    update public.xiangqi_rooms
    set red_ready = true,
        red_seen = (extract(epoch from clock_timestamp()) * 1000)::bigint,
        black_seen = case when black_ready then (extract(epoch from clock_timestamp()) * 1000)::bigint else black_seen end
    where code = v_room.code returning * into v_room;
  elsif v_room.black = auth.uid() and not v_room.black_ready then
    update public.xiangqi_rooms
    set black_ready = true,
        black_seen = (extract(epoch from clock_timestamp()) * 1000)::bigint,
        red_seen = case when red_ready then (extract(epoch from clock_timestamp()) * 1000)::bigint else red_seen end
    where code = v_room.code returning * into v_room;
  end if;

  return next v_room;
end;
$$;

revoke all on function public.ready_xiangqi_room(text) from public;
grant execute on function public.ready_xiangqi_room(text) to authenticated;

create or replace function public.heartbeat_xiangqi_room(p_code text)
returns setof public.xiangqi_rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room public.xiangqi_rooms%rowtype;
  v_now bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  if auth.uid() is null then raise exception 'Bạn cần đăng nhập để cập nhật kết nối.'; end if;
  select * into v_room from public.xiangqi_rooms
  where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Không tìm thấy phòng.'; end if;
  if auth.uid() is distinct from v_room.red and auth.uid() is distinct from v_room.black then
    raise exception 'Bạn không thuộc phòng này.';
  end if;
  if v_room.over is not null or not v_room.red_ready or not v_room.black_ready then
    raise exception 'Ván đấu chưa diễn ra hoặc đã kết thúc.';
  end if;

  if auth.uid() = v_room.red then
    update public.xiangqi_rooms set red_seen = v_now where code = v_room.code returning * into v_room;
  else
    update public.xiangqi_rooms set black_seen = v_now where code = v_room.code returning * into v_room;
  end if;
  return next v_room;
end;
$$;

revoke all on function public.heartbeat_xiangqi_room(text) from public;
grant execute on function public.heartbeat_xiangqi_room(text) to authenticated;

create or replace function public.claim_xiangqi_disconnect(p_code text)
returns setof public.xiangqi_rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room public.xiangqi_rooms%rowtype;
  v_opponent_seen bigint;
  v_result jsonb;
  v_now bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  if auth.uid() is null then raise exception 'Bạn cần đăng nhập để báo mất kết nối.'; end if;
  select * into v_room from public.xiangqi_rooms
  where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Không tìm thấy phòng.'; end if;
  if auth.uid() is distinct from v_room.red and auth.uid() is distinct from v_room.black then
    raise exception 'Bạn không thuộc phòng này.';
  end if;
  if v_room.over is not null then raise exception 'Ván đấu đã kết thúc.'; end if;
  if v_room.red is null or v_room.black is null or not v_room.red_ready or not v_room.black_ready then
    raise exception 'Ván đấu chưa bắt đầu.';
  end if;

  v_opponent_seen := case when auth.uid() = v_room.red then v_room.black_seen else v_room.red_seen end;
  if v_opponent_seen is null or v_opponent_seen + 30000 > v_now then
    raise exception 'Đối thủ vẫn đang kết nối.';
  end if;
  v_result := jsonb_build_object('w', auth.uid() = v_room.red, 'why', 'Đối thủ mất kết nối');
  update public.xiangqi_rooms set over = v_result
  where code = v_room.code returning * into v_room;
  return next v_room;
end;
$$;

revoke all on function public.claim_xiangqi_disconnect(text) from public;
grant execute on function public.claim_xiangqi_disconnect(text) to authenticated;

create or replace function public.rematch_xiangqi_room(p_code text)
returns setof public.xiangqi_rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room public.xiangqi_rooms%rowtype;
  v_rematch public.xiangqi_rooms%rowtype;
  v_code text;
  v_attempt integer;
begin
  if auth.uid() is null then raise exception 'Bạn cần đăng nhập để tái đấu.'; end if;
  select * into v_room from public.xiangqi_rooms
  where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Không tìm thấy phòng.'; end if;
  if auth.uid() is distinct from v_room.red and auth.uid() is distinct from v_room.black then
    raise exception 'Bạn không thuộc phòng này.';
  end if;
  if v_room.over is null or v_room.red is null or v_room.black is null then
    raise exception 'Ván đấu chưa kết thúc hợp lệ.';
  end if;

  if v_room.rematch_code is not null then
    select * into v_rematch from public.xiangqi_rooms where code = v_room.rematch_code;
    if not found then raise exception 'Không tìm thấy bàn tái đấu.'; end if;
    return next v_rematch;
    return;
  end if;

  for v_attempt in 1..8 loop
    v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 5));
    insert into public.xiangqi_rooms (code, red, black, rn, bn, moves, over, offer)
    values (v_code, v_room.red, v_room.black, v_room.rn, v_room.bn, '[]'::jsonb, null, null)
    on conflict (code) do nothing
    returning * into v_rematch;
    if found then exit; end if;
  end loop;
  if v_rematch.code is null then raise exception 'Không tạo được mã tái đấu.'; end if;

  update public.xiangqi_rooms set rematch_code = v_rematch.code
  where code = v_room.code;
  return next v_rematch;
end;
$$;

revoke all on function public.rematch_xiangqi_room(text) from public;
grant execute on function public.rematch_xiangqi_room(text) to authenticated;

create or replace function public.send_xiangqi_chat(p_code text, p_text text)
returns setof public.xiangqi_room_chat
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room public.xiangqi_rooms%rowtype;
  v_message public.xiangqi_room_chat%rowtype;
  v_now bigint;
  v_name text;
  v_body text;
begin
  if auth.uid() is null then raise exception 'Bạn cần đăng nhập để gửi tin nhắn.'; end if;
  if p_text is null then
    raise exception 'Tin nhắn phải có nội dung và tối đa 280 ký tự.';
  end if;
  v_body := btrim(p_text);
  if v_body = '' or v_body !~ '[^[:space:]]' or char_length(v_body) > 280 then
    raise exception 'Tin nhắn phải có nội dung và tối đa 280 ký tự.';
  end if;
  select * into v_room from public.xiangqi_rooms
  where code = upper(trim(p_code)) for update;
  if not found then raise exception 'Không tìm thấy phòng.'; end if;
  if auth.uid() is distinct from v_room.red and auth.uid() is distinct from v_room.black then
    raise exception 'Bạn không thuộc phòng này.';
  end if;
  v_now := (extract(epoch from clock_timestamp()) * 1000)::bigint;
  if exists (
    select 1 from public.xiangqi_room_chat c
    where c.code = v_room.code and c.player = auth.uid() and c.created > v_now - 1500
  ) then
    raise exception 'Hãy chờ một chút trước khi gửi tin nhắn tiếp theo.';
  end if;

  v_name := case when auth.uid() = v_room.red then v_room.rn else v_room.bn end;
  insert into public.xiangqi_room_chat (code, player, player_name, body, created)
  values (v_room.code, auth.uid(), coalesce(nullif(v_name, ''), 'Người chơi'), v_body, v_now)
  returning * into v_message;
  delete from public.xiangqi_room_chat c
  where c.code = v_room.code and c.id not in (
    select id from public.xiangqi_room_chat
    where code = v_room.code order by id desc limit 100
  );
  return next v_message;
end;
$$;

revoke all on function public.send_xiangqi_chat(text, text) from public, anon, authenticated;
grant execute on function public.send_xiangqi_chat(text, text) to authenticated;

create or replace function public.leave_xiangqi_room(p_code text)
returns setof public.xiangqi_rooms
language plpgsql security definer set search_path = public
as $$
declare
  v_room public.xiangqi_rooms%rowtype;
begin
  if auth.uid() is null then raise exception 'Bạn cần đăng nhập để rời phòng.'; end if;

  select * into v_room from public.xiangqi_rooms
  where code = upper(trim(p_code)) for update;
  if not found then return; end if;
  if auth.uid() is distinct from v_room.red
     and auth.uid() is distinct from v_room.black then
    raise exception 'Bạn không thuộc phòng này.';
  end if;

  delete from public.xiangqi_room_chat where code = v_room.code;
  update public.xiangqi_rooms
  set red = case when red = auth.uid() then null else red end,
      black = case when black = auth.uid() then null else black end,
      rn = case when red = auth.uid() then null else rn end,
      bn = case when black = auth.uid() then null else bn end,
      moves = '[]'::jsonb,
      over = null,
      offer = null,
      red_ready = false,
      black_ready = false,
      red_seen = null,
      black_seen = null,
      rematch_code = null
  where code = v_room.code returning * into v_room;

  if v_room.red is null and v_room.black is null then
    delete from public.xiangqi_rooms where code = v_room.code;
    return;
  end if;

  return next v_room;
end;
$$;

revoke all on function public.leave_xiangqi_room(text) from public;
grant execute on function public.leave_xiangqi_room(text) to authenticated;

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='xiangqi_rooms') then
    alter publication supabase_realtime add table public.xiangqi_rooms;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='xiangqi_room_chat') then
    alter publication supabase_realtime add table public.xiangqi_room_chat;
  end if;
end $$;
