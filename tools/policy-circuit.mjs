import { pathToFileURL } from 'node:url';

// AVAIN migration-policy circuit: encoder + local simulator + self-check.
//
// Formalises the exact netlist that is taped out on TapeOut (X Layer, chain 196).
// Encoding is the one defined by TAP-20 §2:
//   NAND  = 0x00 | a:u24 | b:u24        (7 bytes)
//   LATCH = 0x01 | d:u24                (4 bytes)
//   REF   = 0x02 | cpu:20 | id:u64 | nIn:u8 | nOut:u8 | ins:u24*nIn
// Signals: 0 = const 0, 1 = const 1, inputs at 2..2+nIn-1, then one signal per
// element in record order. Outputs are the LAST nOut signals produced by elements.
//
// Policy predicate (6 inputs, 1 output):
//   allow = toRegistered & permitted & fromRegistered & stateValid
//           & (~isDowngrade | downgradeAllowed)
//
// The migration manager computes the six input bits on chain and asks TapeOut's
// eval() for the decision. This module is the single source of truth for the
// netlist, so the deploy script, the frontend and the tests cannot drift.

export const POLICY_INPUTS = [
  'toRegistered', // requested scheme is registered in the SchemeRegistry
  'permitted', // migration is permitted by policy (from->to pair allowed)
  'isDowngrade', // target scheme has a lower security level than the source
  'downgradeAllowed', // an authorised downgrade path exists for this pair
  'fromRegistered', // the account currently declares the source scheme
  'stateValid', // account has no other migration in flight
];

export const POLICY_N_IN = POLICY_INPUTS.length; // 6
export const POLICY_N_OUT = 1;

/** Reference semantics, independent of the netlist. */
export function referencePolicy(bits) {
  const [toReg, permitted, isDown, downAllowed, fromReg, stateValid] = bits;
  const ok = toReg && permitted && fromReg && stateValid && (!isDown || downAllowed);
  return ok ? 1 : 0;
}

const u24 = (n) => {
  if (!Number.isInteger(n) || n < 0 || n > 0xffffff) throw new Error(`bad u24: ${n}`);
  return [(n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff];
};

/** Build a combinational netlist from a list of {a,b} NAND gates (signal indices). */
export function buildNandNetlist(gates, nIn) {
  const bytes = [];
  let next = 2 + nIn; // first signal produced by an element
  for (const g of gates) {
    for (const ref of [g.a, g.b]) {
      if (!Number.isInteger(ref) || ref < 0) throw new Error(`bad signal ref: ${ref}`);
      if (ref >= next) throw new Error(`NAND: future signal (${ref} >= ${next})`);
    }
    bytes.push(0x00, ...u24(g.a), ...u24(g.b));
    next += 1;
  }
  return Uint8Array.from(bytes);
}

// allow = toReg & permitted & fromReg & stateValid & (~isDowngrade | downgradeAllowed)
// Constants: signal 0 = 0, signal 1 = 1. Inputs: 2=toReg 3=permitted 4=isDown
// 5=downAllowed 6=fromReg 7=stateValid.
export const POLICY_GATES = [
  { a: 2, b: 3, note: 'n1 = ~(toRegistered & permitted)' }, //  s8
  { a: 8, b: 8, note: 't_to = NAND(n1,n1) = toRegistered & permitted' }, // s9
  { a: 6, b: 7, note: 'n2 = ~(fromRegistered & stateValid)' }, // s10
  { a: 10, b: 10, note: 't_from = fromRegistered & stateValid' }, // s11
  { a: 9, b: 11, note: 'n3 = ~(t_to & t_from)' }, // s12
  { a: 12, b: 12, note: 't_base = t_to & t_from' }, // s13
  { a: 5, b: 5, note: 'n_allowed = ~downgradeAllowed' }, // s14
  { a: 4, b: 14, note: 't_ok_down = NAND(isDowngrade, ~downgradeAllowed) = ~isDowngrade | downgradeAllowed' }, // s15
  { a: 13, b: 15, note: 'n_final = ~(t_base & t_ok_down)' }, // s16
  { a: 16, b: 16, note: 'allow = t_base & t_ok_down' }, // s17 (output)
];

export const POLICY_NETLIST = buildNandNetlist(POLICY_GATES, POLICY_N_IN);
export const POLICY_NETLIST_HEX =
  '0x' + Buffer.from(POLICY_NETLIST).toString('hex');

/** TapeOut one beat: NAND-only combinational evaluation. */
export function simulateNand(netlist, nIn, nOut, inputs) {
  const signals = [0, 1];
  for (let i = 0; i < nIn; i++) signals.push(inputs[i] ? 1 : 0);
  let p = 0;
  while (p < netlist.length) {
    const op = netlist[p];
    if (op !== 0x00) throw new Error(`simulateNand: unsupported opcode 0x${op.toString(16)}`);
    const a = (netlist[p + 1] << 16) | (netlist[p + 2] << 8) | netlist[p + 3];
    const b = (netlist[p + 4] << 16) | (netlist[p + 5] << 8) | netlist[p + 6];
    signals.push(signals[a] & signals[b] ? 0 : 1);
    p += 7;
  }
  return signals.slice(signals.length - nOut);
}

const bitsOfInt = (v, n) => Array.from({ length: n }, (_, i) => (v >> i) & 1);

/** Exhaustive check of the netlist against the reference predicate. */
export function verifyPolicyCircuit() {
  const rows = [];
  for (let v = 0; v < 1 << POLICY_N_IN; v++) {
    const bits = bitsOfInt(v, POLICY_N_IN);
    const expected = referencePolicy(bits);
    const [got] = simulateNand(POLICY_NETLIST, POLICY_N_IN, POLICY_N_OUT, bits);
    if (got !== expected) {
      throw new Error(`mismatch at ${bits.join('')}: netlist=${got} ref=${expected}`);
    }
    rows.push({ inputs: bits, allow: got });
  }
  return rows;
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const rows = verifyPolicyCircuit();
  console.log('inputs   :', POLICY_INPUTS.join(', '));
  console.log('gates    :', POLICY_GATES.length, 'NAND');
  console.log('bytes    :', POLICY_NETLIST.length);
  console.log('nIn/nOut :', POLICY_N_IN, '/', POLICY_N_OUT);
  console.log('hex      :', POLICY_NETLIST_HEX);
  console.log(`truth table: ${rows.length}/${rows.length} rows match the reference predicate`);
  const allowed = rows.filter((r) => r.allow === 1).length;
  console.log(`allow rows: ${allowed}/${rows.length}`);
}
