module AuthenticationTest (tests) where

import Application.Contexts.SignIn qualified as SignIn
import Application.Roles.AccountKeeper (AccountKeeper (AccountKeeper))
import Application.Roles.AccountKeeper qualified as AccountKeeper
import Application.Roles.Authorizer (Authorizer (Authorizer))
import Application.Roles.Authorizer qualified as Authorizer
import Data.Either (isLeft, isRight)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Identity.AuthStatus (AuthStatus (AuthStatus))
import Identity.AuthStatus qualified as AuthStatus
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

data Scenario = Scenario
  { provider :: Provider
  , result :: Either Error AuthStatus
  , browserResult :: Either Text ()
  , deviceCode :: Bool
  , openBrowser :: Bool
  }

data Observed = Observed
  { outcome :: Either Error AuthStatus
  , calls :: [Text]
  , opened :: [Text]
  , events :: [Text]
  }

authorization :: Event
authorization = Event.Authorization {url = "https://auth.openai.com/authorize", code = Nothing}

signedIn :: AuthStatus
signedIn =
  AuthStatus
    { authenticated = True
    , account = Just "me@example.com"
    , authMethod = Just "chatgpt"
    }

browserLogin :: Scenario
browserLogin =
  Scenario
    { provider = Provider.Codex
    , result = Right signedIn
    , browserResult = Right ()
    , deviceCode = False
    , openBrowser = True
    }

record :: IORef [a] -> a -> IO ()
record reference value = modifyIORef' reference (value :)

account :: Scenario -> IORef [Text] -> AccountKeeper IO
account scenario calls =
  AccountKeeper
    { provider = scenario.provider
    , login = \deviceCode emit -> do
        record calls ("login device=" <> flag deviceCode)
        emit authorization
        pure scenario.result
    , status = pure (Right signedIn)
    , logout = pure (Right ())
    , models = pure (Right [])
    }
  where
    flag deviceCode
      | deviceCode = "true"
      | otherwise = "false"

browser :: Scenario -> IORef [Text] -> Authorizer IO
browser scenario opened =
  Authorizer {openUrl = \url -> record opened url >> pure scenario.browserResult}

showEvent :: Event -> Text
showEvent = \case
  Event.Authorization {url} -> "authorize " <> url
  Event.Status message -> "status " <> message
  _ -> "other"

run :: Scenario -> IO Observed
run scenario = do
  calls <- newIORef []
  opened <- newIORef []
  events <- newIORef []
  outcome <-
    SignIn.run
      (account scenario calls)
      (browser scenario opened)
      scenario.deviceCode
      scenario.openBrowser
      (record events . showEvent)
  observedCalls <- readIORef calls
  observedOpened <- readIORef opened
  observedEvents <- readIORef events
  pure
    Observed
      { outcome
      , calls = reverse observedCalls
      , opened = reverse observedOpened
      , events = reverse observedEvents
      }

tests :: [TestTree]
tests =
  [ testCase "link is shown and opened" $ do
      observed <- run browserLogin
      assertBool "signed in" (isRight observed.outcome)
      assertEqual "calls" ["login device=false"] observed.calls
      assertEqual "opened" ["https://auth.openai.com/authorize"] observed.opened
      assertEqual "events" ["authorize https://auth.openai.com/authorize"] observed.events
  , testCase "disabled browser only shows link" $ do
      observed <- run browserLogin {openBrowser = False}
      assertEqual "opened" [] observed.opened
      assertEqual "events" 1 (length observed.events)
  , testCase "browser failure keeps login going" $ do
      observed <- run browserLogin {browserResult = Left "no display"}
      assertBool "signed in" (isRight observed.outcome)
      assertEqual
        "events"
        [ "authorize https://auth.openai.com/authorize"
        , "status Could not open a browser; open the link above manually"
        ]
        observed.events
  , testCase "unauthenticated result fails" $ do
      observed <- run browserLogin {result = Right AuthStatus.signedOut, openBrowser = False}
      assertEqual
        "failed"
        (Left (Error.LoginFailed "login completed without authenticated credentials"))
        observed.outcome
  , testCase "Claude device code is rejected before login" $ do
      observed <-
        run browserLogin {provider = Provider.Claude, deviceCode = True, openBrowser = False}
      assertBool "rejected" (isLeft observed.outcome)
      assertEqual "no runtime call" [] observed.calls
  ]
