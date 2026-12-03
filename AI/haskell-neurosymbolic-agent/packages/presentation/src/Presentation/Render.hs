module Presentation.Render
  ( event
  , authStatus
  , signedOut
  , models
  , failure
  , tool
  , session
  , modelChoice
  ) where

import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Identity.AuthStatus (AuthStatus)
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model (Model)
import Identity.Model qualified as Model
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity (ToolActivity)
import Kernel.ToolActivity qualified as ToolActivity

authorization :: Text -> Maybe Text -> Text
authorization url = \case
  Just code -> "Open this link and enter code " <> code <> ":\n  " <> url
  Nothing -> "Open this link to sign in:\n  " <> url

event :: Event -> Maybe Text
event = \case
  Event.Authorization {url, code} -> Just (authorization url code)
  Event.Status message -> Just message
  Event.Session _ -> Nothing
  Event.Text _ -> Nothing
  Event.Tool _ -> Nothing

signedOut :: Provider -> Text
signedOut provider = Provider.displayName provider <> ": signed out; use /login to sign in"

identity :: AuthStatus -> Text
identity status = case (status.account, status.authMethod) of
  (Just account, Just method) -> " as " <> account <> " (" <> method <> ")"
  (Just account, Nothing) -> " as " <> account
  (Nothing, Just method) -> " (" <> method <> ")"
  (Nothing, Nothing) -> ""

authStatus :: Provider -> AuthStatus -> Text
authStatus provider status
  | status.authenticated = Provider.displayName provider <> ": signed in" <> identity status
  | otherwise = signedOut provider

model :: Model -> Text
model entry
  | entry.name == entry.id = entry.id
  | otherwise = entry.id <> "\t" <> entry.name

models :: [Model] -> [Text]
models = map model

failure :: Error -> Text
failure reason = "error: " <> Error.toMessage reason

toolStatus :: ToolActivity.Status -> Text
toolStatus = \case
  ToolActivity.Pending -> "pending"
  ToolActivity.Running -> "running"
  ToolActivity.Completed -> "completed"
  ToolActivity.Failed -> "failed"

tool :: ToolActivity -> Text
tool activity = "• " <> fromMaybe "tool" activity.name <> " " <> toolStatus activity.status

session :: Text -> Text
session identifier = "session: " <> identifier

modelChoice :: Maybe Text -> Text
modelChoice = \case
  Just chosen -> "Using model " <> chosen <> " from the next message."
  Nothing -> "Using the default model from the next message."
