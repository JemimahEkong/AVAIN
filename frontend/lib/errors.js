import { BaseError, ContractFunctionRevertedError, UserRejectedRequestError } from "viem";

/**
 * Custom errors decoded into plain language. Every name here exists in
 * contracts/src; the fallback never hides an unidentified reason.
 */
const MESSAGES = {
  ZeroAddress: "A required address was empty.",
  ZeroSchemeId: "A scheme id cannot be empty.",
  SchemeAlreadyRegistered: "That scheme id is already in the catalogue.",
  SchemeNotRegistered: "That scheme id is not in the catalogue.",
  SchemeNotAvailable: "That scheme is not registered, or is inactive.",
  EmptySchemeName: "The scheme name cannot be empty.",
  SchemeNameTooLong: "The scheme name is longer than 64 bytes.",
  InvalidLevel: "Strength levels run from 1 to 100.",
  TooManySchemes: "The catalogue is full (max 64 schemes).",
  AlreadyDeclared: "This subject already declares that scheme.",
  SchemeNotDeclared: "This subject does not declare that scheme.",
  CannotRevokeActiveScheme: "The active scheme cannot be revoked. Rotate it first.",
  DowngradeRequiresMigration: "A downgrade must go through the migration manager.",
  OnlyMigrationManager: "Only the migration manager can apply a migration.",
  MigrationManagerAlreadySet: "The migration manager is already wired and cannot change.",
  NotRegistrar: "Only an authorised registrar can declare for another address.",
  NotAttestor: "Only an authorised attestor can record a verification claim.",
  NotSelf: "You can only change your own account.",
  TooManyDeclarations: "This subject already declares 16 schemes.",
  AccountNotRegistered: "That account has not declared any capability yet.",
  SameScheme: "The target scheme is already the active scheme.",
  InvalidTtl: "The validity window must be between 1 second and 30 days.",
  RequestAlreadyPending: "A migration request is already open for this account.",
  UnknownRequest: "No migration request has that id.",
  NotRequestOwner: "Only the account that created the request can act on it.",
  RequestNotPending: "That request is no longer pending.",
  PolicyDenied: "The TapeOut policy circuit denied this migration.",
  ProcessorHasNoCode: "The configured TapeOut processor has no code on this chain.",
  WrongCircuitShape: "The circuit is not the 6-input, 1-output policy circuit.",
  NetlistDigestMismatch: "The netlist on chain does not match the pinned digest.",
  EmptyDecision: "The circuit returned no decision byte.",
  NotWriter: "The activity log does not accept writes from this contract.",
  SeqOutOfRange: "That activity sequence number does not exist.",
  EntryOverwritten: "That activity entry has been overwritten by the ring buffer.",
  StaleKeyVersion: "The request is stale: the key version changed since it was created.",
};

export function decodeErrorName(error) {
  let current = error;
  for (let i = 0; current && i < 8; i += 1) {
    if (current instanceof ContractFunctionRevertedError || current?.name === "ContractFunctionRevertedError") {
      return current.data?.errorName || null;
    }
    current = current.cause;
  }
  return null;
}

export function describeError(error) {
  if (!error) return "";
  if (error instanceof UserRejectedRequestError || /user rejected|denied transaction/i.test(error?.message || "")) {
    return "You rejected the request in your wallet.";
  }

  const name = decodeErrorName(error);
  if (name) return MESSAGES[name] || `Reverted on chain: ${name}.`;

  let current = error;
  for (let i = 0; current && i < 8; i += 1) {
    if (current.shortMessage) return current.shortMessage;
    if (current.reason && typeof current.reason === "string") return current.reason;
    current = current.cause;
  }

  if (error instanceof BaseError) return error.shortMessage;
  return (error.message || "Something went wrong").split("\n")[0];
}
