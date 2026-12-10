module Chat.CodexPolicy
  ( Approval (..)
  , Sandbox (..)
  , CodexPolicy (..)
  , default_
  , approvals
  , sandboxes
  , approvalToText
  , approvalOfText
  , sandboxToText
  , sandboxOfText
  ) where

import Data.List (find)
import Data.Text (Text)

data Approval = Untrusted | OnRequest | Never
  deriving stock (Eq, Show, Enum, Bounded)

data Sandbox = ReadOnly | WorkspaceWrite | DangerFullAccess
  deriving stock (Eq, Show, Enum, Bounded)

data CodexPolicy = CodexPolicy
  { approval :: Approval
  , sandbox :: Sandbox
  }
  deriving stock (Eq, Show)

default_ :: CodexPolicy
default_ = CodexPolicy {approval = OnRequest, sandbox = WorkspaceWrite}

approvals :: [Approval]
approvals = [minBound .. maxBound]

sandboxes :: [Sandbox]
sandboxes = [minBound .. maxBound]

approvalToText :: Approval -> Text
approvalToText = \case
  Untrusted -> "untrusted"
  OnRequest -> "on-request"
  Never -> "never"

sandboxToText :: Sandbox -> Text
sandboxToText = \case
  ReadOnly -> "read-only"
  WorkspaceWrite -> "workspace-write"
  DangerFullAccess -> "danger-full-access"

findByName :: (a -> Text) -> [a] -> Text -> Maybe a
findByName toText candidates value =
  find (\candidate -> toText candidate == value) candidates

approvalOfText :: Text -> Maybe Approval
approvalOfText = findByName approvalToText approvals

sandboxOfText :: Text -> Maybe Sandbox
sandboxOfText = findByName sandboxToText sandboxes
