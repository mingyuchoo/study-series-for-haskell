module SignInTest (tests) where

import Data.Text (Text)
import Identity.AuthStatus (AuthStatus (AuthStatus))
import Identity.AuthStatus qualified as AuthStatus
import Identity.SignIn (SignIn)
import Identity.SignIn qualified as SignIn
import Kernel.Error qualified as Error
import Kernel.Provider qualified as Provider
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

status :: Bool -> AuthStatus
status authenticated =
  AuthStatus {authenticated, account = Just "me@example.com", authMethod = Nothing}

run :: [SignIn.Signal] -> (SignIn, Int)
run = foldl' advance (SignIn.start, 0)
  where
    advance (state, events) signal =
      let (next, emitted) = SignIn.step state signal
       in (next, events + length emitted)

link :: Text -> SignIn.Signal
link url = SignIn.LinkOffered {url, code = Nothing}

tests :: [TestTree]
tests =
  [ testCase "authenticated status resumes signed in" $ do
      assertEqual
        "signed in"
        (Just (Right (status True)))
        (SignIn.outcome (SignIn.resume (status True)))
      assertEqual "awaiting link" SignIn.start (SignIn.resume (status False))
  , testCase "unfinished sign-in concludes as failure" $ do
      assertEqual
        "did not finish"
        (Left (Error.LoginFailed "Claude login did not finish"))
        (SignIn.conclude Provider.Claude SignIn.Verifying)
      assertEqual
        "finished"
        (Right (status True))
        (SignIn.conclude Provider.Codex (SignIn.SignedIn (status True)))
  , testCase "signed-in status is required" $ do
      assertEqual
        "signed out"
        (Left (Error.SignedOut Provider.Claude))
        (AuthStatus.requireSignedIn Provider.Claude (status False))
      assertEqual
        "signed in"
        (Right ())
        (AuthStatus.requireSignedIn Provider.Claude (status True))
  , testCase "repeated links are announced once" $
      assertEqual "announcements" 2 (snd (run [link "a", link "a", link "b", link "b"]))
  , testCase "verified account signs in" $
      assertEqual
        "signed in"
        (Just (Right (status True)))
        ( SignIn.outcome . fst $
            run [link "a", SignIn.RuntimeSucceeded, SignIn.StatusRead (status True)]
        )
  , testCase "unauthenticated status fails" $
      case SignIn.outcome (fst (run [SignIn.RuntimeSucceeded, SignIn.StatusRead (status False)])) of
        Just (Left (Error.LoginFailed _)) -> pure ()
        other -> assertBool ("unexpected outcome: " <> show other) False
  , testCase "finished sign-in ignores signals" $ do
      let (state, events) =
            run [SignIn.Broke Error.TimedOut, link "late", SignIn.StatusRead (status True)]
      assertEqual "events" 0 events
      assertEqual "still failed" (Just (Left Error.TimedOut)) (SignIn.outcome state)
  , testCase "in-progress sign-in has no outcome" $ do
      let (state, _) = run [link "a", SignIn.RuntimeSucceeded]
      assertEqual "verifying" SignIn.Verifying state
      assertEqual "no outcome" Nothing (SignIn.outcome state)
  ]
