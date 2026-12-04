{-@ LIQUID "--no-totality" @-}
module Identity.SignIn
  ( SignIn (..)
  , Signal (..)
  , start
  , resume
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

{-@ measure concluded :: SignIn -> Bool
      concluded AwaitingLink = false
      concluded (LinkShown shown offered) = false
      concluded Verifying = false
      concluded (SignedIn status) = true
      concluded (Failed failure) = true
  @-}

{-@ step :: state:SignIn -> Signal -> ({v:SignIn | concluded state => v == state}, [Event]) @-}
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
