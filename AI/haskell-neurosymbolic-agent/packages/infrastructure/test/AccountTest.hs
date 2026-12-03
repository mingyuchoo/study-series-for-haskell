module AccountTest (tests) where

import Application.Roles.AccountKeeper (AccountKeeper)
import Application.Roles.AccountKeeper qualified as AccountKeeper
import Data.Either (isRight)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Fixture qualified
import Identity.AuthStatus (AuthStatus)
import Identity.AuthStatus qualified as AuthStatus
import Identity.Model qualified as Model
import Infrastructure.AntigravityAccount qualified as AntigravityAccount
import Infrastructure.ClaudeAccount qualified as ClaudeAccount
import Infrastructure.CodexAccount qualified as CodexAccount
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Support qualified
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

showStatus :: Either Error AuthStatus -> Text
showStatus = \case
  Right current -> flag current.authenticated <> fromMaybe "-" current.account
  Left failure -> Error.toMessage failure
  where
    flag authenticated
      | authenticated = "true "
      | otherwise = "false "

showEvent :: Event -> Text
showEvent = \case
  Event.Authorization {url, code} -> url <> " " <> fromMaybe "-" code
  Event.Status _ -> "status"
  _ -> "other"

login :: AccountKeeper IO -> Bool -> IO (Text, [Text])
login account deviceCode = do
  events <- newIORef []
  result <- account.login deviceCode (\event -> modifyIORef' events (showEvent event :))
  seen <- readIORef events
  pure (showStatus result, reverse seen)

status :: AccountKeeper IO -> IO Text
status account = showStatus <$> account.status

claude :: String -> IO (AccountKeeper IO)
claude name = ClaudeAccount.make <$> Support.context Provider.Claude name

codex :: String -> IO (AccountKeeper IO)
codex name = CodexAccount.make <$> Support.context Provider.Codex name

antigravity :: String -> IO (AccountKeeper IO)
antigravity name = AntigravityAccount.make <$> Support.context Provider.Antigravity name

tests :: [TestTree]
tests =
  [ testCase "Claude login cycle" $ do
      account <- claude "claude-cycle"
      status account >>= assertEqual "signed out" "false -"
      login account False
        >>= assertEqual
          "login"
          ("true me@example.com", ["https://claude.com/cai/oauth/authorize?state=fixture -"])
      status account >>= assertEqual "signed in" "true me@example.com"
      account.logout >>= assertBool "logout" . isRight
      status account >>= assertEqual "signed out again" "false -"
  , testCase "Claude login failure is reported" . Support.withScenario "login-fails" $ do
      account <- claude "claude-fail"
      (outcome, _) <- login account False
      assertEqual
        "failed"
        "Sign-in failed: Claude login failed; retry in a local browser"
        outcome
  , testCase "Claude models are aliases" $ do
      account <- claude "claude-models"
      models <- Support.ok <$> account.models
      assertEqual "models" ["sonnet", "opus", "haiku"] (map (.id) models)
  , testCase "Codex login cycle" $ do
      account <- codex "codex-cycle"
      status account >>= assertEqual "signed out" "false -"
      login account False
        >>= assertEqual
          "browser login"
          ("true me@example.com", ["https://auth.openai.com/authorize?state=fixture -"])
      account.logout >>= assertBool "logout" . isRight
      login account True
        >>= assertEqual
          "device login"
          ("true me@example.com", ["https://auth.openai.com/codex/device ABCD"])
  , testCase "Codex rejected login is reported" . Support.withScenario "login-rejected" $ do
      account <- codex "codex-reject"
      (outcome, _) <- login account False
      assertEqual "rejected" "Sign-in failed: login was not approved" outcome
  , testCase "Codex models follow pages" $ do
      account <- codex "codex-models"
      models <- Support.ok <$> account.models
      assertEqual
        "models"
        [("first", "First"), ("second", "Second")]
        [(model.id, model.name) | model <- models]
  , testCase "Codex repeated cursor stops" . Support.withScenario "repeat-cursor" $ do
      account <- codex "codex-repeat"
      models <- account.models
      Support.checkError "repeat" (Error.ProtocolViolation "invalid model pagination") models
  , testCase "Antigravity login cycle" $ do
      account <- antigravity "agy-cycle"
      status account >>= assertEqual "signed out" "false -"
      login account False >>= assertEqual "login" ("true -", ["status"])
      login account False >>= assertEqual "already signed in" ("true -", [])
      status account >>= assertEqual "signed in" "true -"
      account.logout >>= assertBool "logout" . isRight
      status account >>= assertEqual "signed out again" "false -"
  , testCase "Antigravity rejected login is reported" . Support.withScenario "login-rejected" $ do
      account <- antigravity "agy-reject"
      (outcome, _) <- login account False
      assertEqual "rejected" "Sign-in failed: Google sign-in was not completed" outcome
  , testCase "Antigravity models come from a closed session" $ do
      context <- Support.context Provider.Antigravity "agy-models"
      let account = AntigravityAccount.make context
      account.models >>= Support.checkError "signed out" (Error.SignedOut Provider.Antigravity)
      _ <- login account False
      models <- Support.ok <$> account.models
      closed <- Support.recorded context "closed"
      assertEqual
        "models"
        [("gemini-test", "Gemini Test")]
        [(model.id, model.name) | model <- models]
      assertEqual "closed" (Fixture.parse "{'sessionId':'agy-session'}") closed
  , testCase "Antigravity old protocol is rejected" . Support.withScenario "old-protocol" $ do
      account <- antigravity "agy-old"
      account.status
        >>= Support.checkError
          "version"
          (Error.ProtocolViolation "Antigravity ACP protocol version 1 is required")
  , testCase "missing runtime is reported" $ do
      context <- Support.context Provider.Codex "codex-missing"
      let account =
            CodexAccount.make context {RuntimeContext.executable = "haskell-agent-missing-runtime"}
      account.status
        >>= Support.checkError "missing" (Error.RuntimeNotFound "haskell-agent-missing-runtime")
  ]
