#!/usr/bin/env bash
# AVAIN — X Layer Mainnet (chain 196) deployment driver.
#
# Nothing here runs by accident:
#   * every forge script also enforces chain 196 + AVAIN_CONFIRM=DEPLOY-MAINNET;
#   * this driver only broadcasts when you pass --broadcast explicitly;
#   * without --broadcast it prints the exact commands and exits (a dry plan).
#
# Usage:
#   ./script/deploy-mainnet.sh preflight            # read-only checks
#   ./script/deploy-mainnet.sh plan                 # print commands, do nothing
#   ./script/deploy-mainnet.sh deploy --broadcast   # real mainnet deployment
#   ./script/deploy-mainnet.sh resume --broadcast   # continue a partial deployment
#   ./script/deploy-mainnet.sh verify               # read-only post-checks
#
#   ./script/deploy-mainnet.sh deploy --broadcast --fork   # rehearsal on a
#                                                          # LOCAL chain-196 fork
#
# `resume` never deploys ActivityLog / SchemeRegistry / CapabilityRegistry. It
# imports the three contracts that already exist on mainnet, proves they hold
# the expected state (code, owner, seeds, writers), and only then continues at
# BEM approval. Every later step refuses to run twice: an existing processor,
# circuit, gate or manager is reused only when it is verifiably the right one,
# and otherwise the driver stops.
#
# Signing on mainnet uses a Foundry keystore account, never a key in a file:
#   cast wallet import avain-deployer --interactive
#   export ACCOUNT=avain-deployer DEPLOYER=0xYourAddress
#
# Configuration is read from ./contracts/.env.mainnet (optional) or the process
# environment. No address is hard-coded except the verified TapeOut protocol
# contracts and the three registries of the in-progress deployment, which are
# printed and re-checked at runtime.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -f .env.mainnet ]; then
  set -a; . ./.env.mainnet; set +a
fi

CMD="${1:-}"; shift || true
BROADCAST=0; FORK=0; RESUME=0
for arg in "$@"; do
  case "$arg" in
    --broadcast) BROADCAST=1 ;;
    --fork) FORK=1 ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

# ---------------------------------------------------------------- constants
FACTORY="${TAPEOUT_FACTORY:-0x1f09DAeFA827f02CBb40967cc91b259763760761}"
BEM="${BEM_TOKEN:-0x60e62Efa9405d6873C5deaBD4E6CC91c25363952}"
NETLIST=0x0000000200000300000008000008000000060000070000000a00000a0000000900000b0000000c00000c000000050000050000000400000e0000000d00000f00000010000010
MAX_UINT=115792089237316195423570985008687907853269984665640564039457584007913129639935
ZERO_ADDR=0x0000000000000000000000000000000000000000
export AVAIN_CONFIRM="${AVAIN_CONFIRM:-DEPLOY-MAINNET}"
export TAPEOUT_FACTORY="$FACTORY" BEM_TOKEN="$BEM"

# The three contracts already deployed for this mainnet run. `resume` imports
# them instead of deploying a second set. The RESUME_* overrides exist only so
# the same path can be rehearsed against a local state; leave them unset on
# mainnet.
RESUME_ACTIVITY_LOG="${RESUME_ACTIVITY_LOG:-0x3281Eb210b6cF2c35DdC8D785813012f1B51aF42}"
RESUME_SCHEME_REGISTRY="${RESUME_SCHEME_REGISTRY:-0xe36BB058a7C0b6bdEFB92545A3eE2b137411dA0f}"
RESUME_CAPABILITY_REGISTRY="${RESUME_CAPABILITY_REGISTRY:-0x2EA9d158b7A602912f1aeC0703D38FeAdc1b3522}"

if [ "$FORK" = "1" ]; then
  RPC="${RPC:-http://127.0.0.1:8547}"
  # A rehearsal must never point at a remote node: --unlocked signing plus
  # anvil_setBalance are local-only operations, and a fat-fingered RPC would
  # otherwise turn a "rehearsal" into a real mainnet run.
  case "$RPC" in
    http://127.0.0.1:*|http://localhost:*|http://\[::1\]:*) ;;
    *) echo "[stop] --fork requires a loopback RPC, got: $RPC" >&2; exit 1 ;;
  esac
  : "${DEPLOYER:?set DEPLOYER (address) for the fork run}"
  CAST_SIGN=(--unlocked --from "$DEPLOYER")
  SCRIPT_SIGN=(--unlocked --sender "$DEPLOYER")
else
  RPC="${MAINNET_RPC:-https://rpc.xlayer.tech}"
  : "${DEPLOYER:?set DEPLOYER to your EOA address}"
  # The keystore is only needed to sign; read-only modes (preflight, plan,
  # verify) must work without one, so this is enforced below for --broadcast.
  if [ -n "${ACCOUNT:-}" ]; then
    # `cast send` signs with the keystore account itself and takes no --sender:
    # Foundry 1.4.x rejects --sender there ("unexpected argument"). The forge
    # scripts still need --sender so the broadcast address is known up front.
    CAST_SIGN=(--account "$ACCOUNT")
    SCRIPT_SIGN=(--account "$ACCOUNT" --sender "$DEPLOYER")
  else
    CAST_SIGN=()
    SCRIPT_SIGN=()
  fi
fi
export RPC DEPLOYER

# Refuse to broadcast unless the RPC really is X Layer mainnet. This runs before
# any transaction is built, so a misconfigured URL cannot become a stray deploy.
if [ "$BROADCAST" = "1" ]; then
  if [ "$FORK" != "1" ]; then
    : "${ACCOUNT:?set ACCOUNT to your Foundry keystore account name (see cast wallet import)}"
  fi
  LIVE_CHAIN=$(cast chain-id --rpc-url "$RPC" 2>/dev/null || echo unknown)
  [ "$LIVE_CHAIN" = "196" ] || { echo "[stop] RPC chain id is $LIVE_CHAIN, expected 196" >&2; exit 1; }
fi

say()  { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m[ok]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[stop]\033[0m %s\n' "$*" >&2; exit 1; }

LOG="$(mktemp -d)/step.log"
run_script() { # $1 = contract name, rest = extra env already exported
  local name="$1"; shift
  local flags=()
  if [ "$BROADCAST" = "1" ]; then flags+=(--broadcast --slow); fi
  say "forge script $name ${flags[*]-}"
  forge script "script/$name.s.sol:$name" --rpc-url "$RPC" -vv "${flags[@]}" \
    "${SCRIPT_SIGN[@]}" 2>&1 | tee "$LOG"
  grep -q "FAIL" "$LOG" && die "$name reported FAIL"
  return 0
}
grab() { # $1 = key
  grep -oE "$1=0x[0-9a-fA-F]{40}" "$LOG" | tail -1 | cut -d= -f2 || true
}
grab_num() {
  grep -oE "$1=[0-9]+" "$LOG" | tail -1 | cut -d= -f2 || true
}
cast_call() { cast call "$@" --rpc-url "$RPC"; }
same_addr() { # case-insensitive address comparison (cast returns EIP-55)
  [ "$(printf '%s' "${1:-}" | tr 'A-F' 'a-f')" = "$(printf '%s' "${2:-}" | tr 'A-F' 'a-f')" ]
}
has_code() {
  local code
  code=$(cast code "$1" --rpc-url "$RPC" 2>/dev/null || true)
  [ -n "$code" ] && [ "$code" != "0x" ]
}
# Every state-changing cast call goes through here: it applies the cast-specific
# signing flags, prints the transaction result, and aborts on a non-1 status.
cast_send() { # $1 = human label, rest = cast send arguments
  local label="$1"; shift
  say "$label"
  if ! cast send "$@" --rpc-url "$RPC" "${CAST_SIGN[@]}" 2>&1 | tee "$LOG"; then
    die "$label failed - see the cast output above"
  fi
  local status hash
  status=$(grep -E '^status[[:space:]]' "$LOG" | tail -1 | awk '{print $2}')
  [ "$status" = "1" ] || die "$label failed: status ${status:-unknown}"
  hash=$(grep -E '^transactionHash[[:space:]]' "$LOG" | tail -1 | awk '{print $2}')
  ok "$label -> tx ${hash:-?} (status 1)"
}

# ---------------------------------------------------------------- preflight
preflight() {
  say "preflight (read-only)"
  forge script script/Preflight.s.sol:Preflight --rpc-url "$RPC" 2>&1 | tee "$LOG"
  grep -q "PREFLIGHT: PASS" "$LOG" || die "preflight failed - nothing was sent"
  ok "preflight passed"
}

# ------------------------------------------------------------------- resume
# Prove the three live registries are exactly what DeployAll would have created:
# real code, same owner, correct immutable links, writer permissions and the
# three seeded schemes. Nothing here writes.
resume_import_and_verify() {
  say "resume: importing the three existing registries (read-only)"
  export AVAIN_ACTIVITY_LOG="$RESUME_ACTIVITY_LOG"
  export AVAIN_SCHEME_REGISTRY="$RESUME_SCHEME_REGISTRY"
  export AVAIN_CAPABILITY_REGISTRY="$RESUME_CAPABILITY_REGISTRY"

  local chain
  chain=$(cast chain-id --rpc-url "$RPC") || die "cannot read the chain id from $RPC"
  [ "$chain" = "196" ] || die "chain id is $chain, expected 196"

  local name addr
  for pair in \
    "ActivityLog:$AVAIN_ACTIVITY_LOG" \
    "SchemeRegistry:$AVAIN_SCHEME_REGISTRY" \
    "CapabilityRegistry:$AVAIN_CAPABILITY_REGISTRY"; do
    name="${pair%%:*}"; addr="${pair#*:}"
    [ "$addr" != "$ZERO_ADDR" ] || die "$name address is zero"
    has_code "$addr" || die "$name at $addr has no contract code on chain 196"
    ok "$name $addr (code present)"
  done

  local owner
  for pair in \
    "ActivityLog:$AVAIN_ACTIVITY_LOG" \
    "SchemeRegistry:$AVAIN_SCHEME_REGISTRY" \
    "CapabilityRegistry:$AVAIN_CAPABILITY_REGISTRY"; do
    name="${pair%%:*}"; addr="${pair#*:}"
    owner=$(cast_call "$addr" "owner()(address)")
    same_addr "$owner" "$DEPLOYER" \
      || die "$name owner is $owner, expected the deployer $DEPLOYER"
    ok "$name owner is $DEPLOYER"
  done

  same_addr "$(cast_call "$AVAIN_SCHEME_REGISTRY" "activityLog()(address)")" "$AVAIN_ACTIVITY_LOG" \
    || die "SchemeRegistry is not bound to ActivityLog $AVAIN_ACTIVITY_LOG"
  same_addr "$(cast_call "$AVAIN_CAPABILITY_REGISTRY" "schemeRegistry()(address)")" "$AVAIN_SCHEME_REGISTRY" \
    || die "CapabilityRegistry is not bound to SchemeRegistry $AVAIN_SCHEME_REGISTRY"
  same_addr "$(cast_call "$AVAIN_CAPABILITY_REGISTRY" "activityLog()(address)")" "$AVAIN_ACTIVITY_LOG" \
    || die "CapabilityRegistry is not bound to ActivityLog $AVAIN_ACTIVITY_LOG"
  ok "registry immutables match the imported addresses"

  [ "$(cast_call "$AVAIN_ACTIVITY_LOG" "isWriter(address)(bool)" "$AVAIN_SCHEME_REGISTRY")" = "true" ] \
    || die "SchemeRegistry is not an ActivityLog writer"
  [ "$(cast_call "$AVAIN_ACTIVITY_LOG" "isWriter(address)(bool)" "$AVAIN_CAPABILITY_REGISTRY")" = "true" ] \
    || die "CapabilityRegistry is not an ActivityLog writer"
  ok "ActivityLog writers are in place"

  local count
  count=$(cast_call "$AVAIN_SCHEME_REGISTRY" "schemeCount()(uint256)" | awk '{print $1}')
  [ "$count" = "3" ] \
    || die "SchemeRegistry holds $count schemes, expected the 3 seeds - refusing to re-seed"

  local seed scheme level id live_level
  for seed in "ECDSA-SECP256K1:1" "Ed25519:2" "ML-DSA-65:3"; do
    scheme="${seed%%:*}"; level="${seed##*:}"
    id=$(cast keccak "$scheme")
    [ "$(cast_call "$AVAIN_SCHEME_REGISTRY" "isRegistered(bytes32)(bool)" "$id")" = "true" ] \
      || die "scheme $scheme ($id) is not registered"
    [ "$(cast_call "$AVAIN_SCHEME_REGISTRY" "isActive(bytes32)(bool)" "$id")" = "true" ] \
      || die "scheme $scheme is registered but inactive"
    live_level=$(cast_call "$AVAIN_SCHEME_REGISTRY" "levelOf(bytes32)(uint8)" "$id")
    [ "$live_level" = "$level" ] || die "scheme $scheme has level $live_level, expected $level"
    ok "scheme $scheme registered at level $level"
  done

  # The wiring step sets this exactly once, so a non-zero value means the run is
  # already past `WireContracts` and must not be resumed here.
  local manager
  manager=$(cast_call "$AVAIN_CAPABILITY_REGISTRY" "migrationManager()(address)")
  if [ -n "$manager" ] && [ "$manager" != "$ZERO_ADDR" ]; then
    die "CapabilityRegistry already points at MigrationManager $manager - the wiring step ran, so there is nothing left to resume; run ./script/deploy-mainnet.sh verify"
  fi
  ok "CapabilityRegistry has no MigrationManager yet - the resume point is valid"
}

# ---------------------------------------------------------- steps 1-3: deploy
deploy_registries() {
  run_script DeployAll
  ACTIVITY_LOG=$(grab AVAIN_ACTIVITY_LOG); SCHEME_REGISTRY=$(grab AVAIN_SCHEME_REGISTRY)
  CAPABILITY_REGISTRY=$(grab AVAIN_CAPABILITY_REGISTRY)
  [ -n "$ACTIVITY_LOG" ] || die "ActivityLog address not captured"
  export AVAIN_ACTIVITY_LOG="$ACTIVITY_LOG" AVAIN_SCHEME_REGISTRY="$SCHEME_REGISTRY" \
         AVAIN_CAPABILITY_REGISTRY="$CAPABILITY_REGISTRY"
  ok "ActivityLog $ACTIVITY_LOG"
  ok "SchemeRegistry $SCHEME_REGISTRY"
  ok "CapabilityRegistry $CAPABILITY_REGISTRY"
}

# ------------------------------------------------------- step 4: processor
# Never creates a second processor for the same name. An existing one is reused
# only when the factory recognises it (isCPU) or its transistors report our name.
ensure_processor() {
  local name="${AVAIN_CPU_NAME:-AVAIN Policy}"
  local transistors

  if [ -n "${AVAIN_PROCESSOR:-}" ]; then
    PROCESSOR="$AVAIN_PROCESSOR"
    [ "$(cast_call "$FACTORY" "isCPU(address)(bool)" "$PROCESSOR")" = "true" ] \
      || die "AVAIN_PROCESSOR $PROCESSOR is not registered on factory $FACTORY"
    ok "reusing processor $PROCESSOR (AVAIN_PROCESSOR)"
  else
    # The factory has no owner index, so a full scan would mean thousands of
    # RPC calls. The processor from an interrupted run is necessarily among the
    # newest, so only the last AVAIN_SCAN_DEPTH are inspected. Pass
    # AVAIN_PROCESSOR to skip the scan entirely.
    local count depth i cpu cpu_name found=""
    count=$(cast_call "$FACTORY" "cpuCount()(uint256)" | awk '{print $1}')
    depth="${AVAIN_SCAN_DEPTH:-8}"
    i=$((count > depth ? count - depth : 0))
    [ "$count" -eq 0 ] || ok "scanning processors $i..$((count - 1)) of $count for an existing '$name'"
    while [ "$i" -lt "$count" ]; do
      cpu=$(cast_call "$FACTORY" "cpuAt(uint256)(address)" "$i" 2>/dev/null || true)
      if [ -n "$cpu" ] && [ "$cpu" != "$ZERO_ADDR" ]; then
        transistors=$(cast_call "$cpu" "transistors()(address)" 2>/dev/null || true)
        cpu_name=$(cast_call "$transistors" "cpuName()(string)" 2>/dev/null | tr -d '"\r' | sed 's/[[:space:]]*$//' || true)
        if [ "$cpu_name" = "$name" ]; then
          [ -z "$found" ] \
            || die "more than one processor is named '$name' ($found and $cpu) - set AVAIN_PROCESSOR to the one to resume"
          found="$cpu"
        fi
      fi
      i=$((i + 1))
    done

    if [ -n "$found" ]; then
      PROCESSOR="$found"
      ok "found existing processor $PROCESSOR (name '$name') - not creating a second one"
    else
      cast_send "approve BEM for the factory (deployFee is charged in BEM, not OKB)" \
        "$BEM" "approve(address,uint256)" "$FACTORY" "$MAX_UINT"

      local before after
      before=$(cast_call "$FACTORY" "cpuCount()(uint256)" | awk '{print $1}')
      cast_send "create AVAIN processor (createCPU)" \
        "$FACTORY" "createCPU(string,string,string,uint256,uint256)" \
        "$name" "${AVAIN_CPU_SYMBOL:-AVPOL}" \
        "${AVAIN_CPU_STORY:-AVAIN cryptographic migration policy}" \
        "${AVAIN_CPU_SUPPLY:-100000}" "${AVAIN_CPU_MINT_PRICE:-0}"
      after=$(cast_call "$FACTORY" "cpuCount()(uint256)" | awk '{print $1}')
      [ "$after" -eq $((before + 1)) ] || die "cpuCount did not advance ($before -> $after)"
      PROCESSOR=$(cast_call "$FACTORY" "cpuAt(uint256)(address)" "$before")
      ok "if this run is interrupted again, resume with AVAIN_PROCESSOR=$PROCESSOR"
      [ "$(cast_call "$FACTORY" "isCPU(address)(bool)" "$PROCESSOR")" = "true" ] \
        || die "factory did not register the new processor"
      ok "created processor $PROCESSOR"
    fi
  fi

  TRANSISTORS=$(cast_call "$PROCESSOR" "transistors()(address)")
  has_code "$TRANSISTORS" || die "processor $PROCESSOR reports no transistors contract"
  export AVAIN_PROCESSOR="$PROCESSOR" AVAIN_TRANSISTORS="$TRANSISTORS"
  ok "transistors $TRANSISTORS"
}

# --------------------------------------------------- steps 5-6: mint + tapeout
ensure_nand() {
  NAND=$(cast_call "$TRANSISTORS" "balanceOf(address,uint256)(uint256)" "$DEPLOYER" 0 | awk '{print $1}')
  if [ "${NAND:-0}" = "0" ]; then
    cast_send "approve BEM for transistors (protocolFee is charged per mint tx)" \
      "$BEM" "approve(address,uint256)" "$TRANSISTORS" "$MAX_UINT"
    cast_send "mint 32 NAND" "$TRANSISTORS" "mint(uint256,uint256)" 0 32
    NAND=$(cast_call "$TRANSISTORS" "balanceOf(address,uint256)(uint256)" "$DEPLOYER" 0 | awk '{print $1}')
  else
    ok "NAND already minted (balance $NAND) - skipping the mint"
  fi
  [ "${NAND:-0}" != "0" ] || die "mint produced no NAND balance"
  [ "$NAND" -ge 10 ] || die "NAND balance $NAND is too low for tapeout (it burns 10)"
  ok "NAND balance $NAND"
}

ensure_circuit() {
  local next fee
  next=$(cast_call "$PROCESSOR" "nextId()(uint256)" | awk '{print $1}')
  if [ "${next:-0}" != "0" ]; then
    [ -n "${AVAIN_CIRCUIT_ID:-}" ] \
      || die "processor $PROCESSOR already has circuit id $next - set AVAIN_CIRCUIT_ID=$next to reuse it instead of taping out a second circuit"
    [ "$AVAIN_CIRCUIT_ID" = "$next" ] \
      || die "AVAIN_CIRCUIT_ID=$AVAIN_CIRCUIT_ID but the processor's latest circuit id is $next"
    CIRCUIT_ID="$AVAIN_CIRCUIT_ID"
    ok "reusing existing circuit id $CIRCUIT_ID (no second tapeout)"
  else
    [ -z "${AVAIN_CIRCUIT_ID:-}" ] \
      || die "AVAIN_CIRCUIT_ID=$AVAIN_CIRCUIT_ID is set but processor $PROCESSOR has no circuit"
    fee=$(cast_call "$PROCESSOR" "TAPEOUT_FEE()(uint256)" | awk '{print $1}')
    cast_send "tape out the policy netlist (msg.value == TAPEOUT_FEE == $fee wei)" \
      "$PROCESSOR" "tapeout(bytes,uint32,uint32)" "$NETLIST" 6 1 --value "$fee"
    CIRCUIT_ID=$(cast_call "$PROCESSOR" "nextId()(uint256)" | awk '{print $1}')
    [ "${CIRCUIT_ID:-0}" != "0" ] || die "circuit id is zero after tapeout"
    ok "circuit id $CIRCUIT_ID"
  fi
  export AVAIN_CIRCUIT_ID="$CIRCUIT_ID"
}

# ------------------------------------------------- steps 8-9: gate + manager
ensure_gate_and_manager() {
  local existing
  existing=$(cast_call "$AVAIN_CAPABILITY_REGISTRY" "migrationManager()(address)")
  if [ -n "$existing" ] && [ "$existing" != "$ZERO_ADDR" ]; then
    die "CapabilityRegistry already points at MigrationManager $existing - wiring already ran, so there is nothing to resume; run ./script/deploy-mainnet.sh verify"
  fi

  if [ -n "${AVAIN_POLICY_GATE:-}" ] || [ -n "${AVAIN_MIGRATION_MANAGER:-}" ]; then
    [ -n "${AVAIN_POLICY_GATE:-}" ] && [ -n "${AVAIN_MIGRATION_MANAGER:-}" ] \
      || die "set both AVAIN_POLICY_GATE and AVAIN_MIGRATION_MANAGER, or neither"
    GATE="$AVAIN_POLICY_GATE"; MM="$AVAIN_MIGRATION_MANAGER"
    has_code "$GATE" || die "AVAIN_POLICY_GATE $GATE has no code"
    has_code "$MM" || die "AVAIN_MIGRATION_MANAGER $MM has no code"
    same_addr "$(cast_call "$GATE" "processor()(address)")" "$PROCESSOR" \
      || die "gate $GATE is not bound to processor $PROCESSOR"
    [ "$(cast_call "$GATE" "circuitId()(uint256)" | awk '{print $1}')" = "$CIRCUIT_ID" ] \
      || die "gate $GATE is not bound to circuit id $CIRCUIT_ID"
    [ "$(cast_call "$GATE" "netlistIntact()(bool)")" = "true" ] \
      || die "gate $GATE reports a netlist that no longer matches its pin"
    same_addr "$(cast_call "$MM" "gate()(address)")" "$GATE" \
      || die "manager $MM is not bound to gate $GATE"
    same_addr "$(cast_call "$MM" "schemeRegistry()(address)")" "$AVAIN_SCHEME_REGISTRY" \
      || die "manager $MM is not bound to SchemeRegistry"
    same_addr "$(cast_call "$MM" "capabilities()(address)")" "$AVAIN_CAPABILITY_REGISTRY" \
      || die "manager $MM is not bound to CapabilityRegistry"
    same_addr "$(cast_call "$MM" "activityLog()(address)")" "$AVAIN_ACTIVITY_LOG" \
      || die "manager $MM is not bound to ActivityLog"
    ok "reusing existing gate $GATE and manager $MM"
  else
    export TAPEOUT_PROCESSOR="$PROCESSOR" TAPEOUT_CIRCUIT_ID="$CIRCUIT_ID"
    run_script DeployGateAndMM
    GATE=$(grab AVAIN_POLICY_GATE); MM=$(grab AVAIN_MIGRATION_MANAGER)
    [ -n "$GATE" ] || die "gate address not captured"
    [ -n "$MM" ] || die "migration manager address not captured"
    ok "gate $GATE"
    ok "migration manager $MM"
  fi
  export AVAIN_POLICY_GATE="$GATE" AVAIN_MIGRATION_MANAGER="$MM"
}

# --------------------------------------------- steps 4-11, shared by both paths
continue_from_bem() {
  ensure_processor
  ensure_nand
  ensure_circuit

  # ---- step 7: verify shape + digest before any gate is deployed
  run_script VerifyCircuit
  ok "circuit verified against the pinned digest"

  # ---- steps 8-9: gate + migration manager
  ensure_gate_and_manager

  # ---- step 10: wiring + pair policies
  run_script WireContracts
  ok "wiring complete"

  # ---- step 11: read-only verification
  run_script VerifyDeployment || die "post-deployment verification failed"
}

resume_plan() {
  cat <<EOF

DRY PLAN (resume) — nothing was sent. ActivityLog, SchemeRegistry and
CapabilityRegistry are imported as-is from chain 196, never redeployed:

  import   ActivityLog        $RESUME_ACTIVITY_LOG
  import   SchemeRegistry     $RESUME_SCHEME_REGISTRY
  import   CapabilityRegistry $RESUME_CAPABILITY_REGISTRY
  verify   code, owner, immutables, ActivityLog writers, 3 seeded schemes
  preflight (read-only, hard gate)
  1  cast send  BEM        approve(FACTORY, max)            (free: allowance only)
  2  cast send  FACTORY    createCPU(...)                   (deployFee, 0.1 BEM)
  3  cast send  BEM        approve(TRANSISTORS, max)        (free: allowance only)
  4  cast send  TRANSISTORS mint(0, 32)                     (protocolFee, 0.01 BEM)
  5  cast send  PROCESSOR  tapeout(NETLIST, 6, 1)           (TAPEOUT_FEE, 0.0013 OKB)
  6  forge script VerifyCircuit                             (read-only, 64-row table)
  7  forge script DeployGateAndMM --broadcast               (gate + migration manager)
  8  forge script WireContracts   --broadcast               (writers, manager, pair policies)
  9  forge script VerifyDeployment                          (read-only, 38 checks)

An existing processor, circuit, gate or manager is reused only after it is
verified to be the right one; otherwise the run stops rather than duplicating it.

Re-run with: ./script/deploy-mainnet.sh resume --broadcast
EOF
}

# ------------------------------------------------------------------- deploy
deploy() {
  # Rehearsal only: fund the fork BEFORE preflight, since preflight checks
  # balances. Never runs on mainnet (guarded by FORK).
  if [ "$BROADCAST" = "1" ] && [ "$FORK" = "1" ]; then
    say "funding the local fork (rehearsal only, never on mainnet)"
    cast rpc anvil_setBalance "$DEPLOYER" 0x56BC75E2D63100000 --rpc-url "$RPC" >/dev/null
    local key; key=$(cast index address "$DEPLOYER" 5)
    cast rpc anvil_setStorageAt "$BEM" "$key" 0x000000000000000000000000000000000000000000000000000000003b9aca00 \
      --rpc-url "$RPC" >/dev/null
    # Commit the injected state into a block: forge pins its fork snapshot at
    # the head block, so un-mined storage writes are invisible to it.
    cast rpc evm_mine --rpc-url "$RPC" >/dev/null
    ok "fork funded (100 OKB, 10 BEM)"
  fi

  if [ "$BROADCAST" != "1" ]; then
    if [ "$RESUME" = "1" ]; then
      resume_plan
      exit 0
    fi
    cat <<'EOF'

DRY PLAN — nothing was sent. The commands that would run with --broadcast:

  1  forge script script/DeployAll.s.sol:DeployAll            --broadcast
       deploys ActivityLog, SchemeRegistry, CapabilityRegistry; sets writers;
       seeds ECDSA-SECP256K1 (L1), Ed25519 (L2), ML-DSA-65 (L3)
  2  cast send  BEM        approve(FACTORY, max)               (free: allowance only)
  3  cast send  FACTORY    createCPU(...)                      (charges deployFee, 0.1 BEM)
  4  cast send  BEM        approve(TRANSISTORS, max)          (free: allowance only)
  5  cast send  TRANSISTORS mint(0, 32)                        (charges protocolFee, 0.01 BEM)
  6  cast send  PROCESSOR  tapeout(NETLIST, 6, 1)               (charges TAPEOUT_FEE, 0.0013 OKB)
  7  forge script script/VerifyCircuit.s.sol:VerifyCircuit    (read-only, 64-row table)
  8  forge script script/DeployGateAndMM.s.sol:DeployGateAndMM --broadcast
       deploys TapeoutPolicyGate (digest-pinned) + MigrationManager
  9  forge script script/WireContracts.s.sol:WireContracts     --broadcast
       writers, one-shot migration manager, three pair policies
 10  forge script script/VerifyDeployment.s.sol:VerifyDeployment (read-only)

Steps 2-6 use `cast send`, not `forge script`: the factory creates the
circuits contract with CREATE2, and forge's script simulation re-executes the
call, colliding with itself (CreateCollision). CreateProcessor.s.sol is kept
as the documented alternative but is not used by this driver.

If steps 1-3 already happened on mainnet, do not re-run them: use
  ./script/deploy-mainnet.sh resume --broadcast

Re-run with: ./script/deploy-mainnet.sh deploy --broadcast
EOF
    # Informational only: an unfunded or unset wallet must not stop the plan
    # from being printed. --broadcast still runs preflight as a hard gate.
    say "preflight (read-only, informational)"
    forge script script/Preflight.s.sol:Preflight --rpc-url "$RPC" 2>&1 | tee "$LOG" \
      | grep -E "\[(PASS|FAIL)\]|PREFLIGHT:" || true
    exit 0
  fi

  if [ "$RESUME" = "1" ]; then
    resume_import_and_verify
    preflight
    ok "resume point confirmed - continuing from BEM approval (DeployAll is not run)"
  else
    preflight
    deploy_registries
  fi

  continue_from_bem

  say "deployment finished"
  cat <<EOF
AVAIN_ACTIVITY_LOG=$AVAIN_ACTIVITY_LOG
AVAIN_SCHEME_REGISTRY=$AVAIN_SCHEME_REGISTRY
AVAIN_CAPABILITY_REGISTRY=$AVAIN_CAPABILITY_REGISTRY
AVAIN_PROCESSOR=$PROCESSOR
AVAIN_TRANSISTORS=$TRANSISTORS
AVAIN_CIRCUIT_ID=$CIRCUIT_ID
AVAIN_POLICY_GATE=$GATE
AVAIN_MIGRATION_MANAGER=$MM
EOF
}

case "$CMD" in
  preflight) preflight ;;
  plan)      BROADCAST=0; deploy ;;
  deploy)    deploy ;;
  resume)    RESUME=1; deploy ;;
  verify)    preflight; run_script VerifyDeployment ;;
  *) echo "usage: $0 {preflight|plan|deploy|resume|verify} [--broadcast] [--fork]" >&2; exit 2 ;;
esac
