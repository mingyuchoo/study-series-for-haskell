module Kernel.Error
  ( Error (..)
  , toMessage
  , violation
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider

data Error
  = RuntimeNotFound Text
  | SignedOut Provider
  | ProfileBusy
  | ProfileUnavailable Text
  | LoginFailed Text
  | TurnFailed Text
  | ProtocolViolation Text
  | RuntimeStartFailed Text
  | ProcessFailed Int
  | ProcessTerminated
  | TimedOut
  | Cancelled
  | InvalidInput Text
  | VerifierNotFound Text
  | VerifierFailed Text
  deriving stock (Eq, Show)

violation :: Text -> Either Error a
violation = Left . ProtocolViolation

toMessage :: Error -> Text
toMessage = \case
  RuntimeNotFound executable ->
    "Native runtime "
      <> Text.pack (show executable)
      <> " was not found; install it on PATH or set HASKELL_AGENT_<PROVIDER>_EXECUTABLE"
  SignedOut provider ->
    Provider.displayName provider <> " is signed out; use /login to sign in"
  ProfileBusy ->
    "Another operation is using this provider profile; finish or cancel it first"
  ProfileUnavailable reason ->
    "The provider profile directory is unavailable: " <> reason
  LoginFailed reason -> "Sign-in failed: " <> reason
  TurnFailed reason -> "The agent turn failed: " <> reason
  ProtocolViolation reason ->
    "The native runtime sent an unexpected response: " <> reason
  ProcessFailed status ->
    "The native runtime exited with status " <> Text.pack (show status)
  RuntimeStartFailed reason ->
    "The native runtime could not be started: " <> reason
  ProcessTerminated -> "The native runtime was terminated by a signal"
  TimedOut -> "The operation timed out; try again"
  Cancelled -> "Cancelled"
  InvalidInput reason -> reason
  VerifierNotFound executable ->
    "Verifier "
      <> Text.pack (show executable)
      <> " was not found; install it on PATH or set HASKELL_AGENT_LEAN_EXECUTABLE"
  VerifierFailed reason -> "The verifier could not check the proof: " <> reason
