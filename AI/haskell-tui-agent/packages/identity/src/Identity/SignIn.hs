module Identity.SignIn
  ( SignIn (..)
  , Signal (..)
  , start
  , resume
  , settled
  , step
  , accept
  , outcome
  , conclude
  ) where

import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Identity.AuthStatus (AuthStatus (..))
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider

data SignIn
  = AwaitingLink
  | LinkShown {url :: Text, code :: Maybe Text}
  | Verifying
  | SignedIn AuthStatus
  | Failed Error
  deriving stock (Eq, Show)

data Signal
  = LinkOffered {url :: Text, code :: Maybe Text}
  | RuntimeSucceeded
  | StatusRead AuthStatus
  | Broke Error
  deriving stock (Eq, Show)

{-@ measure settled @-}
settled :: SignIn -> Bool
settled (SignedIn _) = True
settled (Failed _) = True
settled AwaitingLink = False
settled (LinkShown _ _) = False
settled Verifying = False

{-@ start :: {state:SignIn | not (settled state)} @-}
start :: SignIn
start = AwaitingLink

resume :: AuthStatus -> SignIn
resume status
  | status.authenticated = SignedIn status
  | otherwise = AwaitingLink

accept :: AuthStatus -> Either Error AuthStatus
accept status
  | status.authenticated = Right status
  | otherwise =
      Left (Error.LoginFailed "login completed without authenticated credentials")

settle :: AuthStatus -> SignIn
settle status = either Failed SignedIn (accept status)

offer :: Text -> Maybe Text -> (SignIn, [Event])
offer url code = (LinkShown {url, code}, [Event.Authorization {url, code}])

{-@ step :: state:SignIn -> Signal -> ({next:SignIn | settled state => next == state}, [Event]) @-}
step :: SignIn -> Signal -> (SignIn, [Event])
step state signal = case (state, signal) of
  (SignedIn _, _) -> (state, [])
  (Failed _, _) -> (state, [])
  (_, Broke failure) -> (Failed failure, [])
  (_, StatusRead status) -> (settle status, [])
  (LinkShown {url = shown}, LinkOffered {url}) | shown == url -> (state, [])
  (AwaitingLink, LinkOffered {url, code}) -> offer url code
  (LinkShown {}, LinkOffered {url, code}) -> offer url code
  (Verifying, LinkOffered {}) -> (state, [])
  (AwaitingLink, RuntimeSucceeded) -> (Verifying, [])
  (LinkShown {}, RuntimeSucceeded) -> (Verifying, [])
  (Verifying, RuntimeSucceeded) -> (Verifying, [])

{-@ outcome :: state:SignIn -> {result:Maybe (Either Error AuthStatus) | isJust result <=> settled state} @-}
outcome :: SignIn -> Maybe (Either Error AuthStatus)
outcome = \case
  SignedIn status -> Just (Right status)
  Failed failure -> Just (Left failure)
  AwaitingLink -> Nothing
  LinkShown {} -> Nothing
  Verifying -> Nothing

conclude :: Provider -> SignIn -> Either Error AuthStatus
conclude provider state =
  fromMaybe
    (Left (Error.LoginFailed (Provider.displayName provider <> " login did not finish")))
    (outcome state)
