#!/usr/bin/env bash
# Stage 2 rehearsal: create AVAIN's TapeOut processor, mint NAND, tape out the
# migration-policy circuit — entirely on a local Anvil fork of X Layer mainnet.
#
# No real transaction is broadcast: every step is sent to the fork.
#
# Usage:
#   anvil --fork-url https://rpc.xlayer.tech --chain-id 196 --port 8545 --auto-impersonate &
#   ./script/rehearse-fork.sh
#
# Then run the Solidity side:
#   X_LAYER_RPC=http://127.0.0.1:8545 AVAIN_CIRCUITS=... AVAIN_TRANSISTORS=... \
#   AVAIN_CIRCUIT_ID=1 forge test --match-contract ForkRehearsal -vv
set -euo pipefail

RPC="${RPC:-http://127.0.0.1:8545}"
FACTORY="${FACTORY:-0x1f09DAeFA827f02CBb40967cc91b259763760761}"
BEM="${BEM:-0x60e62Efa9405d6873C5deaBD4E6CC91c25363952}"
# Whose BEM/OKB the fork is funded with (impersonated via --auto-impersonate).
FEE_PAYER="${FEE_PAYER:-0x8bB2886F055fe24c6146b1018420150b3a2286F8}"
MAX_UINT=115792089237316195423570985008687907853269984665640564039457584007913129639935

NETLIST=0x0000000200000300000008000008000000060000070000000a00000a0000000900000b0000000c00000c000000050000050000000400000e0000000d00000f00000010000010

say() { printf '\n\033[1;36m%s\033[0m\n' "$*"; }

say "fork: $(cast chain-id --rpc-url "$RPC") / block $(cast block-number --rpc-url "$RPC")"
cast chain-id --rpc-url "$RPC" | grep -qx 196 || { echo "not chain 196"; exit 1; }

say "1. fund the impersonated payer (fork only, no real funds)"
cast rpc anvil_setBalance "$FEE_PAYER" 0x56BC75E2D63100000 --rpc-url "$RPC" >/dev/null
# BEM is an OFT-style ERC20 and keeps balances at mapping slot 5. Writing that
# slot gives the payer 10 BEM on the fork, so the script never depends on a
# stranger's live token balance (which changes between fork blocks).
BEM_SLOT="${BEM_SLOT:-5}"
BEM_UNITS_HEX=0x000000000000000000000000000000000000000000000000000000003b9aca00
BAL_KEY=$(cast index address "$FEE_PAYER" "$BEM_SLOT")
cast rpc anvil_setStorageAt "$BEM" "$BAL_KEY" "$BEM_UNITS_HEX" --rpc-url "$RPC" >/dev/null
BEM_BAL=$(cast call "$BEM" "balanceOf(address)(uint256)" "$FEE_PAYER" --rpc-url "$RPC" | awk '{print $1}')
echo "BEM balance: $BEM_BAL (slot $BEM_SLOT)"
[ "$BEM_BAL" != "0" ] || { echo "failed to fund BEM"; exit 1; }

say "2. approve BEM for the factory (deployFee is charged in BEM, 8 decimals)"
cast send --unlocked --from "$FEE_PAYER" "$BEM" "approve(address,uint256)" "$FACTORY" "$MAX_UINT" \
  --rpc-url "$RPC" >/dev/null
DEPLOY_FEE=$(cast call "$FACTORY" "deployFee()(uint256)" --rpc-url "$RPC" | awk '{print $1}')
echo "deployFee: $DEPLOY_FEE BEM units"

say "3. createCPU (value 0: the deploy fee is not native)"
CPU_COUNT=$(cast call "$FACTORY" "cpuCount()(uint256)" --rpc-url "$RPC" | awk '{print $1}')
echo "cpuCount before: $CPU_COUNT"
cast send --unlocked --from "$FEE_PAYER" "$FACTORY" \
  "createCPU(string,string,string,uint256,uint256)" \
  "AVAIN Policy" "AVPOL" "AVAIN cryptographic migration policy" 100000 0 \
  --rpc-url "$RPC" >/dev/null

NEW_INDEX=$CPU_COUNT
CIRCUITS=$(cast call "$FACTORY" "cpuAt(uint256)(address)" "$NEW_INDEX" --rpc-url "$RPC")
TRANSISTORS=$(cast call "$CIRCUITS" "transistors()(address)" --rpc-url "$RPC")
echo "processor   : $CIRCUITS"
echo "transistors : $TRANSISTORS"
[ "$(cast call "$FACTORY" "isCPU(address)(bool)" "$CIRCUITS" --rpc-url "$RPC")" = "true" ] \
  || { echo "processor not registered"; exit 1; }

say "4. approve BEM for the transistors contract, then mint 32 NAND"
cast send --unlocked --from "$FEE_PAYER" "$BEM" "approve(address,uint256)" "$TRANSISTORS" "$MAX_UINT" \
  --rpc-url "$RPC" >/dev/null
cast send --unlocked --from "$FEE_PAYER" "$TRANSISTORS" "mint(uint256,uint256)" 0 32 --value 0 \
  --rpc-url "$RPC" >/dev/null
echo "NAND balance: $(cast call "$TRANSISTORS" "balanceOf(address,uint256)(uint256)" "$FEE_PAYER" 0 --rpc-url "$RPC" | awk '{print $1}')"

say "5. tape out the 10-gate policy circuit (msg.value == TAPEOUT_FEE exactly)"
FEE=$(cast call "$CIRCUITS" "TAPEOUT_FEE()(uint256)" --rpc-url "$RPC" | awk '{print $1}')
echo "TAPEOUT_FEE: $FEE wei"
cast send --unlocked --from "$FEE_PAYER" "$CIRCUITS" "tapeout(bytes,uint32,uint32)" \
  "$NETLIST" 6 1 --value "$FEE" --rpc-url "$RPC" >/dev/null

CID=$(cast call "$CIRCUITS" "nextId()(uint256)" --rpc-url "$RPC" | awk '{print $1}')
say "6. circuit #$CID"
echo -n "circuitInfo: "; cast call "$CIRCUITS" "circuitInfo(uint256)(uint32,uint32,uint32,uint32)" "$CID" --rpc-url "$RPC" | tr '\n' ' '; echo
echo -n "NAND left  : "; cast call "$TRANSISTORS" "balanceOf(address,uint256)(uint256)" "$FEE_PAYER" 0 --rpc-url "$RPC" | awk '{print $1}'

cat <<EOF

Run the Solidity verification:
  X_LAYER_RPC=$RPC \\
  AVAIN_CIRCUITS=$CIRCUITS \\
  AVAIN_TRANSISTORS=$TRANSISTORS \\
  AVAIN_CIRCUIT_ID=$CID \\
  forge test --match-contract ForkRehearsal -vv
EOF
