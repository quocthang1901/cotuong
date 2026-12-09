const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const html = fs.readFileSync(path.join(__dirname, '..', 'KyDai-CoTuong.html'), 'utf8');
const engine = html.match(/<script id="eng">([\s\S]*?)<\/script>/);
assert.ok(engine, 'the page should contain its embedded chess engine');
const repetition = html.match(/function repetitionResult\(key\)\{[\s\S]*?\nfunction check\(/);
assert.ok(repetition, 'the page should implement threefold-repetition adjudication');
const chaseLogic = html.match(/function continuousChase\(start,end\)\{[\s\S]*?\nfunction check\(/);
assert.ok(chaseLogic, 'the page should detect continuous pursuit in repeated positions');

const context = vm.createContext({});
vm.runInContext(
  `${engine[1]};globalThis.engineApi={att,legal,parse,doMove,undoMove,search,hashBoard,hashAfter,ev};`,
  context,
);
const { att, legal, parse, doMove, undoMove, search, hashBoard, hashAfter, ev } = context.engineApi;
const repetitionContext = vm.createContext({ G: { positionHistory: [], hist: [] } });
vm.runInContext(`${repetition[0].replace(/\nfunction check\($/, '')};globalThis.repetitionApi={repetitionResult};`, repetitionContext);
const START = 'rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR';
const appHelpers = html.match(/const VN=\{k:'Tướng'[\s\S]*?function boardAt\(ply\)\{[^\n]*\}/);
assert.ok(appHelpers, 'the page should provide notation and replay helpers');
const appContext = vm.createContext({ START, G: { hist: [] }, parse, doMove });
vm.runInContext(`${appHelpers[0]};globalThis.appApi={moveNotations,boardAt,acceptDrawOffer,isLowTime,shouldWarnBeforeUnload};`, appContext);
const roomClient = html.match(/(function onRoom\(\)\{[^\n]*\})\nfunction applyRoomUpdate\(data\)\{[^\n]*\}\n(let wq=Promise\.resolve\(\);function push\(o\)\{[\s\S]*?return wq\})\n\$\('#fc'\)/);
assert.ok(roomClient, 'the page should synchronize online room state through its room client');
const roomUi = [
  html.match(/function leaveRoom\(\)\{[^\n]*\}/),
  html.match(/function showRoom\(\)\{[\s\S]*?\}(?=\nasync function rematchRoom)/),
];
assert.ok(roomUi.every(Boolean), 'the page should hide room creation while a room is open');
const roomUpdate = html.match(/function applyRoomUpdate\(data\)\{[^\n]*\}/);
assert.ok(roomUpdate, 'the remaining player should reset to a waiting room when someone leaves');
const modeUi = html.match(/function syncModeUi\(\)\{[^\n]*\}/);
assert.ok(modeUi, 'the page should show only the controls for the active game mode');
const chatClient = [
  html.match(/function appendChatMessage\(message\)\{[^\n]*\}/),
  html.match(/async function sendQuickChat\(body\)\{[^\n]*\}/),
  html.match(/async function sendChatInput\(\)\{[^\n]*\}/),
];
assert.ok(chatClient.every(Boolean), 'the page should provide room-scoped quick chat');
const shareClient = html.match(/async function shareInvite\(\)\{[^\n]*\}/);
assert.ok(shareClient, 'the page should provide shareable room invitations');
const authRequest = html.match(/async function authRequest\(mode,email,password\)\{[^\n]*\}/);
assert.ok(authRequest, 'the page should route registration and login through Supabase Auth');
const authErrorText = html.match(/function authErrorText\(error\)\{[^\n]*\}/);
assert.ok(authErrorText, 'the page should explain Supabase Auth errors in Vietnamese');
const openingBook = html.match(/const OPENING_BOOK=\{[\s\S]*?\n\};\nfunction openingBookMove\(history,legalMoves,random=Math\.random\)\{[^\n]*\}/);
assert.ok(openingBook, 'the AI should use a curated opening repertoire');
const repetitionNotice = html.match(/function repetitionNotice\(occurrences\)\{[^\n]*\}/);
assert.ok(repetitionNotice, 'the page should warn when a position has repeated twice');
const checkSource = html.match(/function check\(\)\{[\s\S]*?\nfunction save\(\)\{/);
assert.ok(checkSource, 'the game should update its repetition warning during adjudication');
const soundSource = html.match(/function sound\(kind\)\{[^\n]*\}/);
assert.ok(soundSource, 'the game should provide distinct sound cues');
const pieceThemeSource = html.match(/function applyPieceTheme\(mode\)\{[^\n]*\}/);
const soundPreferenceSource = html.match(/function applySoundPreference\(enabled\)\{[^\n]*\}/);
assert.ok(pieceThemeSource, 'the game should allow choosing and saving a piece style');
assert.ok(soundPreferenceSource, 'the game should allow saving the sound preference');

const openingContext = vm.createContext({ START });
vm.runInContext(
  `${engine[1]};${openingBook[0]};globalThis.openingApi={parse,legal,doMove,openingBookMove,OPENING_BOOK};`,
  openingContext,
);

function emptyBoard() {
  return Array(90).fill('');
}

function perft(board, red, depth) {
  if (depth === 0) return 1;
  let count = 0;
  for (const move of legal(board, red)) {
    const captured = doMove(board, move);
    count += perft(board, !red, depth - 1);
    undoMove(board, move, captured);
  }
  return count;
}

test('starting-position move generation matches Xiangqi perft counts', () => {
  const board = parse(START);
  assert.deepEqual([1, 2, 3].map(depth => perft(board, true, depth)), [44, 1920, 79666]);
});

test('homepage artwork uses a Xiangqi river and pieces instead of chess pawn glyphs', () => {
  assert.match(html, /楚 河　漢 界/);
  assert.match(html, /帥<\/tspan>/);
  assert.match(html, /<div class="ink-rider left">俥<\/div>/);
  assert.doesNotMatch(html, /♟|♞|♜|♛|♚/);
});

test('facing generals attack each other on an unobstructed file', () => {
  const board = emptyBoard();
  board[4] = 'k';
  board[85] = 'K';

  assert.equal(att(board, true), true);
  assert.equal(att(board, false), true);
});

test('a piece between generals blocks the flying-general attack', () => {
  const board = emptyBoard();
  board[4] = 'k';
  board[40] = 'p';
  board[85] = 'K';

  assert.equal(att(board, true), false);
  assert.equal(att(board, false), false);
});

test('a move that exposes facing generals is illegal', () => {
  const board = emptyBoard();
  board[4] = 'k';
  board[49] = 'R';
  board[85] = 'K';
  const exposeFile = 49 * 100 + 48;

  assert.equal(legal(board, true).includes(exposeFile), false);
});

test('Vietnamese notation uses the moving side file numbers', () => {
  appContext.G.hist = [{ m: 54 * 100 + 45, check: false }];
  assert.equal(appContext.appApi.moveNotations()[0], 'Tốt 1 tấn 1');

  appContext.G.hist = [{ m: 27 * 100 + 36, check: false }];
  assert.equal(appContext.appApi.moveNotations()[0], 'Tốt 9 tấn 1');
});

test('replay board matches the selected ply without changing the saved history', () => {
  const move = 54 * 100 + 45;
  appContext.G.hist = [{ m: move, check: false }];

  const replay = appContext.appApi.boardAt(1);
  assert.equal(replay[45], 'P');
  assert.equal(replay[54], '');
  assert.equal(appContext.G.hist.length, 1);
});

test('AI search returns a legal move and position hashes restore after undo', () => {
  const board = parse(START);
  const before = hashBoard(board, true);
  const move = search(board, true, 1, 1000);
  assert.ok(legal(board, true).includes(move.m));

  const m = 54 * 100 + 45;
  const [h1, h2] = before;
  const incremented = hashAfter(board, m, h1, h2);
  const captured = doMove(board, m);
  assert.deepEqual(incremented, hashBoard(board, false));
  undoMove(board, m, captured);
  assert.deepEqual(hashBoard(board, true), before);
  assert.equal(captured, '');
});

test('every curated opening book move is legal in its recorded position', () => {
  const { parse: parseOpening, legal: legalOpening, doMove: moveOpening, OPENING_BOOK: book } = openingContext.openingApi;
  for (const [line, candidates] of Object.entries(book)) {
    const board = parseOpening(START);
    const history = line ? line.split(',').map(Number) : [];
    let red = true;
    for (const move of history) {
      assert.ok(legalOpening(board, red).includes(move), `book prefix ${line} must be legal`);
      moveOpening(board, move);
      red = !red;
    }
    const legalMoves = legalOpening(board, red);
    for (const move of candidates) assert.ok(legalMoves.includes(move), `book candidate ${move} must be legal after ${line}`);
    assert.ok(candidates.includes(openingContext.openingApi.openingBookMove(history, legalMoves, () => 0.5)));
  }
});

test('opening book falls back to search for unlisted or no-longer-legal positions', () => {
  const { parse: parseOpening, legal: legalOpening, openingBookMove: pick } = openingContext.openingApi;
  const board = parseOpening(START);

  assert.equal(pick([9999], legalOpening(board, true)), null);
  assert.equal(pick([], []), null);
});

test('repetition notice appears only after the second occurrence', () => {
  const context = vm.createContext({});
  vm.runInContext(`${repetitionNotice[0]};globalThis.repetitionNoticeApi=repetitionNotice;`, context);

  assert.equal(context.repetitionNoticeApi(1), null);
  assert.match(context.repetitionNoticeApi(2), /lặp 2 lần/);
  assert.equal(context.repetitionNoticeApi(3), null);
});

test('game state receives and clears the second-repetition warning', () => {
  let occurrences = 2;
  const game = { b: [], red: true, since: 0, hist: [], positionHistory: [], over: null };
  const context = vm.createContext({
    G: game,
    rec: () => occurrences,
    legal: () => [123],
    repetitionNotice: count => count === 2 ? 'Thế cờ đã lặp 2 lần' : null,
    att: () => false,
  });
  vm.runInContext(`${checkSource[0].replace(/\nfunction save\(\)\{$/, '')};globalThis.checkApi=check;`, context);

  context.checkApi();
  assert.match(game.repeatWarning, /lặp 2 lần/);
  occurrences = 1;
  context.checkApi();
  assert.equal(game.repeatWarning, null);
});

test('move, capture, check, clock and result cues use distinct pitches', () => {
  const pitches = [];
  const audio = {
    state: 'running',
    currentTime: 0,
    destination: {},
    createOscillator() {
      return { frequency: { setValueAtTime(value) { pitches.push(value); } }, connect() {}, start() {}, stop() {} };
    },
    createGain() {
      return { gain: { setValueAtTime() {}, exponentialRampToValueAtTime() {} }, connect() {} };
    },
  };
  const context = vm.createContext({ cfg: { snd: true }, AC: null, window: { AudioContext: function AudioContext() { return audio; } }, console: { warn() {} } });
  vm.runInContext(`${soundSource[0]};globalThis.soundApi=sound;`, context);

  context.soundApi('move');
  assert.deepEqual(pitches.splice(0), [520]);
  context.soundApi('capture');
  assert.deepEqual(pitches.splice(0), [340, 230]);
  context.soundApi('check');
  assert.deepEqual(pitches.splice(0), [740, 940]);
  context.soundApi('clock');
  assert.deepEqual(pitches.splice(0), [880]);
  context.soundApi('result');
  assert.deepEqual(pitches.splice(0), [520, 660, 820]);
});

test('piece style and sound preferences update the UI and persist locally', () => {
  const values = {};
  const root = { dataset: {} };
  const controls = { '#piece-theme': { value: '' }, '#snd': { checked: false } };
  const context = vm.createContext({
    G: null,
    cfg: { snd: true },
    document: { documentElement: root },
    $: selector => controls[selector],
    localStorage: {
      setItem(key, value) { values[key] = value; },
    },
    console: { warn() {} },
  });
  vm.runInContext(`${pieceThemeSource[0]};${soundPreferenceSource[0]};`, context);

  context.applyPieceTheme('vietnamese');
  context.applySoundPreference(false);

  assert.equal(root.dataset.pieceTheme, 'vietnamese');
  assert.equal(controls['#piece-theme'].value, 'vietnamese');
  assert.equal(values.xqpieces, 'vietnamese');
  assert.equal(controls['#snd'].checked, false);
  assert.equal(context.cfg.snd, false);
  assert.equal(values.xqsound, 'false');
});

test('repetition history stores the Zobrist position key', () => {
  const game = { b: parse(START), red: true, hist: [], positionHistory: [], seen: {} };
  const context = vm.createContext({ G: game, hashBoard });
  const recSource = html.match(/function rec\(\)\{[^\n]*\}/);
  assert.ok(recSource, 'the page should record position history');
  vm.runInContext(`${recSource[0]};globalThis.recordPosition=rec;`, context);

  context.recordPosition();
  assert.equal(game.positionHistory[0], hashBoard(game.b, game.red).join(':'));
});

test('piece-square and mobility evaluation stays balanced on the initial board', () => {
  assert.equal(ev(parse(START), true), 0);
});

test('AI accepts a draw only when behind or after 40 full moves', () => {
  assert.equal(appContext.appApi.acceptDrawOffer(80, 20), false);
  assert.equal(appContext.appApi.acceptDrawOffer(0, 20), true);
  assert.equal(appContext.appApi.acceptDrawOffer(500, 80), true);
});

test('leave-page warning is shown only for unfinished live games', () => {
  const active = { hist: [1], over: null };
  assert.equal(appContext.appApi.shouldWarnBeforeUnload(null, 'local', false), false);
  assert.equal(appContext.appApi.shouldWarnBeforeUnload({ hist: [], over: null }, 'local', false), false);
  assert.equal(appContext.appApi.shouldWarnBeforeUnload(active, 'local', false), true);
  assert.equal(appContext.appApi.shouldWarnBeforeUnload({ hist: [], over: null }, 'friend', true), true);
  assert.equal(appContext.appApi.shouldWarnBeforeUnload({ hist: [1], over: {} }, 'local', false), false);
});

test('low-time warning starts at ten seconds and stops at zero', () => {
  assert.equal(appContext.appApi.isLowTime(10001), false);
  assert.equal(appContext.appApi.isLowTime(10000), true);
  assert.equal(appContext.appApi.isLowTime(1), true);
  assert.equal(appContext.appApi.isLowTime(0), false);
});

test('threefold repetition penalizes one-sided perpetual check', () => {
  repetitionContext.G.positionHistory = ['same', 'x', 'same', 'x', 'same'];
  repetitionContext.G.hist = [
    { red: true, check: true },
    { red: false, check: false },
    { red: true, check: true },
    { red: false, check: false },
  ];

  const result = repetitionContext.repetitionApi.repetitionResult('same');
  assert.equal(result.w, false);
  assert.equal(result.why, 'Đỏ thua do chiếu liên tục');
});

test('threefold repetition is a draw when both sides continuously check', () => {
  repetitionContext.G.positionHistory = ['same', 'x', 'same', 'x', 'same'];
  repetitionContext.G.hist = [
    { red: true, check: true },
    { red: false, check: true },
    { red: true, check: true },
    { red: false, check: true },
  ];

  const result = repetitionContext.repetitionApi.repetitionResult('same');
  assert.equal(result.w, null);
  assert.equal(result.why, 'Hòa do hai bên chiếu liên tục');
});

test('threefold repetition penalizes one-sided pursuit of the same piece', () => {
  const fen = '4k4/9/9/4p4/9/9/9/9/4R4/5K3';
  const history = [7667, 403, 6776, 304, 7667, 403, 6776, 304].map((m, i) => ({
    m,
    red: i % 2 === 0,
    check: false,
  }));
  const context = vm.createContext({
    START: fen,
    G: {
      hist: history,
      positionHistory: ['a', 'b', 'c', 'd', 'a', 'b', 'c', 'd', 'a'],
    },
    parse, doMove, legal,
  });
  vm.runInContext(`${chaseLogic[0].replace(/\nfunction check\($/, '')};globalThis.result=repetitionResult('a');`, context);

  assert.equal(context.result.w, false);
  assert.equal(context.result.why, 'Đỏ thua do đuổi bắt liên tục');
});

test('online moves update only allowed columns and endings use the finish RPC', async () => {
  const calls = [];
  const room = { code: 'ABCDE', side: 'r', data: {}, localTurnStarted: 0 };
  const G = { over: null, hist: [], lm: [], busy: false };
  const sb = {
    from(table) {
      return {
        update(payload) {
          calls.push({ kind: 'update', table, payload });
          return {
            eq() { return this; },
            select() { return this; },
            async maybeSingle() {
              return { data: { ...room.data, ...payload }, error: null };
            },
          };
        },
      };
    },
    async rpc(name, args) {
      calls.push({ kind: 'rpc', name, args });
      return { data: [{ ...room.data, over: { w: false, why: 'Đỏ đầu hàng' } }], error: null };
    },
  };
  const context = vm.createContext({
    room, sb, G,
    showRoom() {},
    render() {},
    showRoomResult() {},
    $: () => ({ textContent: '' }),
    console: { error() {} },
  });
  vm.runInContext(`${roomClient[1]};${roomClient[2]};globalThis.pushApi=push;`, context);

  assert.equal(await context.pushApi({ moves: [5445], offer: null }), true);
  assert.equal(calls[0].kind, 'update');
  assert.deepEqual(Object.keys(calls[0].payload).sort(), ['moves', 'offer']);

  assert.equal(await context.pushApi({ over: { w: false, why: 'Đỏ đầu hàng' } }), true);
  assert.equal(calls[1].kind, 'rpc');
  assert.equal(calls[1].name, 'finish_xiangqi_room');
  assert.equal(calls[1].args.p_code, 'ABCDE');
  assert.equal(calls[1].args.p_action, 'resign');
  assert.deepEqual(G.over, { w: false, why: 'Đỏ đầu hàng' });
});

test('online room applies the authoritative server result', () => {
  const serverResult = { w: true, why: 'Hết thời gian' };
  const room = { data: { moves: [], over: serverResult }, localTurnStarted: 0 };
  const G = { hist: [], lm: [], over: { w: false, why: 'local timeout guess' }, busy: false };
  let shownResult;
  const context = vm.createContext({
    room, G,
    showRoom() {},
    render() {},
    showRoomResult(result) { shownResult = result; },
    $: () => ({ textContent: '' }),
  });
  vm.runInContext(`${roomClient[1]};globalThis.onRoomApi=onRoom;`, context);

  context.onRoomApi();
  assert.deepEqual(G.over, serverResult);
  assert.deepEqual(shownResult, serverResult);
});

test('registering as a guest upgrades the existing Supabase identity', async () => {
  const calls = [];
  const guestUser = { id: 'guest-uid', is_anonymous: true };
  const sb = {
    auth: {
      async updateUser(credentials) {
        calls.push({ method: 'updateUser', credentials });
        return { data: { user: { id: guestUser.id, email: credentials.email } }, error: null };
      },
      async signUp(credentials) {
        calls.push({ method: 'signUp', credentials });
        return { data: {}, error: null };
      },
      async signInWithPassword(credentials) {
        calls.push({ method: 'signInWithPassword', credentials });
        return { data: {}, error: null };
      },
    },
  };
  const context = vm.createContext({ authUser: guestUser, sb });
  vm.runInContext(`${authRequest[0]};globalThis.authRequestApi=authRequest;`, context);

  const result = await context.authRequestApi('register', 'player@example.com', 'password123');

  assert.deepEqual(calls.map(call => call.method), ['updateUser']);
  assert.equal(calls[0].credentials.email, 'player@example.com');
  assert.equal(calls[0].credentials.password, 'password123');
  assert.equal(result.data.user.id, 'guest-uid');
});

test('new registrations and existing-account logins use the matching Supabase Auth methods', async () => {
  const calls = [];
  const sb = {
    auth: {
      async updateUser() { calls.push('updateUser'); return { data: {}, error: null }; },
      async signUp() { calls.push('signUp'); return { data: { session: null }, error: null }; },
      async signInWithPassword() { calls.push('signInWithPassword'); return { data: {}, error: null }; },
    },
  };
  const context = vm.createContext({ authUser: null, sb });
  vm.runInContext(`${authRequest[0]};globalThis.authRequestApi=authRequest;`, context);

  await context.authRequestApi('register', 'new@example.com', 'password123');
  await context.authRequestApi('login', 'existing@example.com', 'password123');

  assert.deepEqual(calls, ['signUp', 'signInWithPassword']);
});

test('email rate limits explain the Supabase limit and next steps', () => {
  const context = vm.createContext({});
  vm.runInContext(`${authErrorText[0]};globalThis.authErrorTextApi=authErrorText;`, context);

  const message = context.authErrorTextApi({ message: 'email rate limit exceeded', status: 429 });

  assert.match(message, /2 email\/giờ/);
  assert.match(message, /Hộp thư đến\/Spam/);
  assert.match(message, /SMTP riêng/);
});

test('room controls hide while joined and return after leaving', () => {
  const elements = Object.fromEntries([
    '#fi', '#room-entry', '#fcode', '#ready-btn', '#ready-status',
    '#presence-status', '#claim-disconnect', '#result-rematch',
  ].map(selector => [selector, { hidden: false, disabled: false, textContent: '', style: {} }]));
  const context = vm.createContext({
    room: { code: 'ABCDE', side: 'r', data: {}, connected: {} },
    $: selector => elements[selector],
    setFr() {},
    history: { replaceState() {} },
    location: { pathname: '/', search: '' },
  });
  vm.runInContext(`${roomUi[0][0]};${roomUi[1][0]};globalThis.roomUiApi={leaveRoom,showRoom};`, context);

  context.roomUiApi.showRoom();
  assert.equal(elements['#room-entry'].hidden, true);
  context.room = null;
  context.roomUiApi.leaveRoom();
  assert.equal(elements['#fi'].style.display, 'none');
  assert.equal(elements['#room-entry'].hidden, false);
});

test('a departing player clears chat and resets the remaining game to waiting', () => {
  const game = { hist: [{ m: 1 }], over: { w: true, why: 'Old result' } };
  const log = { textContent: 'old message' };
  const input = { value: 'draft from old game' };
  const status = { textContent: 'old status' };
  const room = {
    data: { red: 'red-user', black: 'black-user', moves: [1] },
    chatIds: new Set(['old-message']),
    localTurnStarted: 10,
  };
  let initCalls = 0;
  let checkCalls = 0;
  let roomRefreshes = 0;
  const context = vm.createContext({
    room,
    G: game,
    init() { initCalls++; game.hist = []; game.over = null; },
    check() { checkCalls++; },
    onRoom() { roomRefreshes++; },
    $: selector => ({ '#chat-log': log, '#chat-input': input, '#chat-status': status })[selector],
  });
  vm.runInContext(`${roomUpdate[0]};globalThis.applyRoomUpdateApi=applyRoomUpdate;`, context);

  context.applyRoomUpdateApi({
    red: 'red-user',
    black: null,
    moves: [],
    over: null,
    turn_started: 20,
  });
  assert.equal(room.data.black, null);
  assert.equal(game.hist.length, 0);
  assert.equal(game.over, null);
  assert.equal(room.chatIds.size, 0);
  assert.equal(log.textContent, '');
  assert.equal(input.value, '');
  assert.equal(status.textContent, '');
  assert.equal(initCalls, 1);
  assert.equal(checkCalls, 1);
  assert.equal(roomRefreshes, 1);
});

test('online controls only show for the friend mode', () => {
  const card = { hidden: false };
  const context = vm.createContext({ cfg: { mode: 'ai' }, $: () => card });
  vm.runInContext(`${modeUi[0]};globalThis.syncModeUiApi=syncModeUi;`, context);

  context.syncModeUiApi();
  assert.equal(card.hidden, true);
  context.cfg.mode = 'local';
  context.syncModeUiApi();
  assert.equal(card.hidden, true);
  context.cfg.mode = 'friend';
  context.syncModeUiApi();
  assert.equal(card.hidden, false);
});

test('free-text chat uses the RPC and renders content as text', async () => {
  const rows = [];
  const log = { children: rows, scrollHeight: 1, scrollTop: 0, appendChild(row) { rows.push(row); } };
  const status = { textContent: '' };
  const input = { value: '<img src=x onerror=alert(1)>', disabled: false };
  const send = { disabled: false };
  const buttons = [{ disabled: false }];
  const room = { code: 'ABCDE', chatIds: new Set() };
  const calls = [];
  const document = {
    createElement(tag) {
      return { tag, children: [], appendChild(child) { this.children.push(child); } };
    },
    createTextNode(text) { return { textContent: text }; },
    querySelectorAll() { return buttons; },
  };
  const sb = {
    async rpc(name, args) {
      calls.push({ name, args });
      return { data: [{ id: String(calls.length), player_name: 'Người chơi', body: args.p_text }], error: null };
    },
  };
  const context = vm.createContext({
    room,
    sb,
    document,
    $: selector => ({
      '#chat-log': log,
      '#chat-input': input,
      '#chat-send': send,
    })[selector] || status,
  });
  vm.runInContext(`${chatClient[0][0]};${chatClient[1][0]};${chatClient[2][0]};`, context);

  await context.sendChatInput();
  assert.equal(calls[0].name, 'send_xiangqi_chat');
  assert.equal(calls[0].args.p_code, 'ABCDE');
  assert.equal(calls[0].args.p_text, '<img src=x onerror=alert(1)>');
  assert.equal(rows.length, 1);
  assert.equal(rows[0].children[1].textContent, '<img src=x onerror=alert(1)>');
  assert.equal(input.value, '');
  assert.equal(status.textContent, 'Đã gửi.');
  assert.equal(buttons[0].disabled, false);
  assert.equal(input.disabled, false);
  assert.equal(send.disabled, false);

  await context.sendQuickChat('   ');
  assert.equal(calls.length, 1);
  await context.sendQuickChat('x'.repeat(281));
  assert.equal(calls.length, 1);
  assert.equal(status.textContent, 'Tin nhắn tối đa 280 ký tự.');
});

test('room invitations prefer native share and fall back to clipboard', async () => {
  const shared = [];
  const copied = [];
  let status = '';
  const context = vm.createContext({
    room: { code: 'ABCDE' },
    location: { origin: 'https://example.test', pathname: '/game/index.html' },
    navigator: {
      async share(value) { shared.push(value); },
      clipboard: { async writeText(value) { copied.push(value); } },
    },
    setFr(value) { status = value; },
  });
  vm.runInContext(`${shareClient[0]};globalThis.shareInviteApi=shareInvite;`, context);

  await context.shareInviteApi();
  assert.equal(shared[0].url, 'https://example.test/game/index.html#ABCDE');
  assert.equal(copied.length, 0);
  assert.equal(status, 'Đã mở bảng chia sẻ.');

  context.navigator.share = undefined;
  await context.shareInviteApi();
  assert.equal(copied[0], 'Chơi cờ tướng với mình! Mã phòng: ABCDE — https://example.test/game/index.html#ABCDE');
  assert.equal(status, 'Đã sao chép lời mời.');
});
