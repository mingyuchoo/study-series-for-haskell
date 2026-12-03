module Main (main) where

import Application.Contexts.TakeCheckedTurn qualified as TakeCheckedTurn
import Application.Contexts.VerifyClaim qualified as VerifyClaim
import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Application.Roles.Verifier qualified as Verifier
import Chat.Completion (Completion (Completion))
import Chat.Completion qualified as Completion
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
import Chat.Prompt qualified as Prompt
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text
import GHC.Stack (HasCallStack)
import Infrastructure.LeanCheck (LeanCheck)
import Infrastructure.LeanCheck qualified as LeanCheck
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Claim qualified as Claim
import Reasoning.Definitions qualified as Definitions
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Inquiry (Inquiry)
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Library qualified as Library
import Reasoning.Policy qualified as Policy
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report)
import Reasoning.Report qualified as Report
import Reasoning.Statement qualified as Statement
import Reasoning.Verdict qualified as Verdict
import Reasoning.Verification qualified as Verification
import System.Directory (getTemporaryDirectory, removePathForcibly)
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import Test.Tasty (TestTree, defaultMain, localOption, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)
import Test.Tasty.Runners (NumThreads (NumThreads))

ok :: (HasCallStack) => Either Error a -> a
ok = either (error . Text.unpack . Error.toMessage) id

admitted :: (HasCallStack) => Either Text a -> a
admitted = either (error . Text.unpack) id

holds :: (HasCallStack) => Text -> Text -> Inquiry
holds statement proof =
  Inquiry.Holds (admitted (Statement.admit statement)) (admitted (Proof.admit proof))

wellFormed :: (HasCallStack) => Text -> Inquiry
wellFormed = Inquiry.WellFormed . admitted . Statement.admit

check :: LeanCheck -> Inquiry -> IO Report
check lean inquiry = ok <$> (LeanCheck.verifier lean).check inquiry

freshRoot :: IO FilePath
freshRoot = do
  temporary <- getTemporaryDirectory
  let root = temporary </> "haskell-agent-test" </> "real-lean"
  removePathForcibly root
  pure root

scripted :: [Text] -> IO (Agent IO)
scripted replies = do
  remaining <- newIORef replies
  pure
    Agent
      { provider = Provider.Claude
      , prompt = \_ _ ->
          atomicModifyIORef' remaining $ \case
            [] -> ([], Left (Error.TurnFailed "the script ran out"))
            reply : rest -> (rest, Right Completion {sessionId = "s", text = reply})
      }

approving :: Operator IO
approving = Operator {emit = const (pure ()), respond = const (pure Interaction.Allow)}

fenced :: Text -> Text
fenced body = "```lean\n" <> body <> "\n```"

tests :: LeanCheck -> FilePath -> [TestTree]
tests lean root =
  [ testCase "a correct proof is verified" $ do
      result <- check lean (holds "∀ n : Nat, n + 0 = n" "intro n\nomega")
      assertEqual
        "verdict"
        Verdict.Verified {axioms = ["propext", "Quot.sound"]}
        (Policy.judge result)
  , testCase "a proof by a classical tactic is verified with its axioms" $ do
      result <- check lean (holds "∀ p q : Prop, p → q → p ∧ q" "intro p q hp hq\ngrind")
      assertEqual
        "verdict"
        Verdict.Verified {axioms = ["propext", "Classical.choice", "Quot.sound"]}
        (Policy.judge result)
  , testCase "a multi-line statement and a structured proof are assembled correctly" $ do
      result <-
        check
          lean
          ( holds
              "∀ n : Nat,\n  n = 0 ∨\n  n > 0"
              "intro n\ncases n with\n| zero =>\n  left\n  rfl\n| succ k =>\n  right\n  omega"
          )
      assertEqual "failures" [] (Report.failures result)
      case Policy.judge result of
        Verdict.Verified {} -> pure ()
        other -> assertFailure ("unexpected verdict " <> show other)
  , testCase "a failing tactic is rejected at its place in the proof" $ do
      result <- check lean (holds "∀ n : Nat, n + 1 = n" "intro n\nomega")
      case Policy.judge result of
        Verdict.Rejected (Verdict.Errors [failure]) -> do
          assertEqual "position" (2, 0) (failure.line, failure.column)
          assertBool "message" ("omega" `Text.isInfixOf` failure.message)
        other -> assertFailure ("unexpected verdict " <> show other)
  , testCase "an unfinished proof is rejected" $ do
      result <- check lean (holds "∀ a b : Nat, a + b = b + a" "intro a b")
      case Policy.judge result of
        Verdict.Rejected (Verdict.Errors [failure]) ->
          assertBool "message" ("unsolved goals" `Text.isPrefixOf` failure.message)
        other -> assertFailure ("unexpected verdict " <> show other)
  , testCase "a false statement cannot be verified by a tactic that gives up" $ do
      result <- check lean (holds "1 = 2" "decide")
      case Policy.judge result of
        Verdict.Rejected (Verdict.Errors _) -> pure ()
        other -> assertFailure ("unexpected verdict " <> show other)
  , testCase "a well-formed statement passes screening" $ do
      result <- check lean (wellFormed "∀ n : Nat, n + 0 = n")
      assertEqual "errors" [] (Policy.screen result)
  , testCase "statements with unknown names or free variables fail screening" $ do
      unknown <- check lean (wellFormed "∀ n : Nat, n + foo = n")
      assertEqual
        "unknown"
        [(1, 15, "Unknown identifier `foo`")]
        [(found.line, found.column, found.message) | found <- Policy.screen unknown]
      free <- check lean (wellFormed "n + 0 = n")
      assertBool "free" (not (null (Policy.screen free)))
      sort <- check lean (wellFormed "Nat")
      assertBool "not a proposition" (not (null (Policy.screen sort)))
  , testCase "a shadowing declaration does not hide the claim" $ do
      diagnostics <-
        ok
          <$> LeanCheck.elaborate
            lean
            ( Text.unlines
                [ "theorem claim :"
                , "  1 = 2"
                , "  := by"
                , "  sorry"
                , "  namespace X"
                , "  theorem claim : True := trivial"
                , "#print axioms _root_.claim"
                ]
            )
      assertEqual
        "announcement"
        ["'claim' depends on axioms: [sorryAx]"]
        [found.message | found <- diagnostics, found.severity == Diagnostic.Information]
  , testCase "a check that exceeds its time is a rejection" $ do
      hurried <-
        ok <$> LeanCheck.prepare (LeanCheck.defaultSettings root) {LeanCheck.timeout = 0.001}
      result <- check hurried (holds "True" "trivial")
      assertEqual "axioms" Nothing result.axioms
      assertEqual "verdict" 1 (length (Report.failures result))
  , testCase "a confined check cannot read a file that an unconfined check can" $ do
      let canary = root </> "canary.txt"
          probe = "#eval (IO.FS.readFile " <> Text.pack (show canary) <> " : IO String)\n"
          leaks checker =
            any (\found -> "secret" `Text.isInfixOf` found.message) . ok
              <$> LeanCheck.elaborate checker probe
      writeFile canary "secret"
      open <-
        ok <$> LeanCheck.prepare (LeanCheck.defaultSettings root) {LeanCheck.sandbox = Nothing}
      exposed <- leaks open
      assertBool "the probe reads the canary without a sandbox" exposed
      case LeanCheck.isolation lean of
        LeanCheck.Confined -> leaks lean >>= assertBool "the canary stays hidden" . not
        LeanCheck.Unconfined reason -> Text.putStrLn ("    not confined: " <> reason)
  , testCase "a property of a defined function is verified and a wrong one refuted" $ do
      let sorting =
            Text.unlines
              [ "def place (x : Nat) : List Nat → List Nat"
              , "  | [] => [x]"
              , "  | y :: ys => if x ≤ y then x :: y :: ys else y :: place x ys"
              , ""
              , "def arrange : List Nat → List Nat"
              , "  | [] => []"
              , "  | x :: xs => place x (arrange xs)"
              ]
          about stated =
            Statement.define
              (admitted (Definitions.admit sorting))
              (admitted (Statement.admit stated))
      shaped <-
        check lean (Inquiry.WellFormed (about "∀ l : List Nat, (arrange l).length = l.length"))
      assertEqual "well formed" [] (Policy.screen shaped)
      kept <-
        check
          lean
          ( Inquiry.Holds
              (about "∀ x : Nat, ∀ l : List Nat, (place x l).length = l.length + 1")
              ( admitted
                  ( Proof.admit
                      "intro x l\ninduction l with\n| nil => rfl\n| cons y ys ih =>\n  unfold place\n  split <;> simp [ih]"
                  )
              )
          )
      case Policy.judge kept of
        Verdict.Verified {} -> pure ()
        other -> assertFailure ("unexpected verdict " <> show other)
      wrong <-
        check
          lean
          ( Inquiry.Fails
              (about "∀ l : List Nat, arrange l = l")
              (admitted (Proof.admit "intro h\nhave contra := h [2, 1]\nsimp [arrange, place] at contra"))
          )
      case Policy.judge wrong of
        Verdict.Verified {} -> pure ()
        other -> assertFailure ("unexpected verdict " <> show other)
  , testCase "a definition that does not terminate is caught when the statement is screened" $ do
      let looping =
            Statement.define
              (admitted (Definitions.admit "def loop (n : Nat) : Nat := loop (n + 1)"))
              (admitted (Statement.admit "loop 0 = loop 0"))
      result <- check lean (Inquiry.WellFormed looping)
      assertBool
        "reported in the definitions"
        ( any
            (\found -> "in the definitions: " `Text.isPrefixOf` found.message)
            (Policy.screen result)
        )
  , testCase "a proof of the negation is accepted for a false statement" $ do
      result <-
        check
          lean
          ( Inquiry.Fails
              (admitted (Statement.admit "∀ n : Nat,\n  ∃ k : Nat, n = 2 * k"))
              (admitted (Proof.admit "intro h\nhave ⟨k, hk⟩ := h 1\nomega"))
          )
      case Policy.judge result of
        Verdict.Verified {} -> pure ()
        other -> assertFailure ("unexpected verdict " <> show other)
  , testCase "a proof of the negation is rejected for a true statement" $ do
      result <-
        check
          lean
          ( Inquiry.Fails
              (admitted (Statement.admit "∀ n : Nat, n + 0 = n"))
              (admitted (Proof.admit "intro h\nomega"))
          )
      assertBool "failures" (not (null (Report.failures result)))
  , testCase "a false claim is refuted end to end with a scripted agent" $ do
      agent <-
        scripted
          [ fenced "∀ n : Nat, ∃ k : Nat, n = 2 * k"
          , "```refutation\nintro h\nhave ⟨k, hk⟩ := h 1\nomega\n```"
          ]
      (_, outcome) <-
        VerifyClaim.run
          agent
          (LeanCheck.verifier lean)
          approving
          (Conversation.start Nothing Provider.Claude Prompt.defaultOptions)
          (ok (Claim.validate "every natural number is even"))
      case outcome of
        Verification.Refuted {statement} ->
          assertEqual "statement" "∀ n : Nat, ∃ k : Nat, n = 2 * k" (Statement.toText statement)
        other -> assertFailure ("unexpected outcome " <> show other)
  , testCase "claims in an answer are checked end to end with a scripted agent" $ do
      agent <-
        scripted
          [ Text.unlines
              [ "Addition is commutative, but not every number is even."
              , "```claim"
              , "∀ a b : Nat, a + b = b + a"
              , ":= by"
              , "intro a b"
              , "omega"
              , "```"
              , "```claim"
              , "∀ n : Nat, ∃ k : Nat, n = 2 * k"
              , ":= by"
              , "intro n"
              , "omega"
              , "```"
              ]
          ]
      seen <- newIORef []
      let listener =
            Operator
              { emit = \event -> modifyIORef' seen (event :)
              , respond = const (pure Interaction.Deny)
              }
      _ <-
        TakeCheckedTurn.run
          False
          agent
          (LeanCheck.verifier lean)
          listener
          (Conversation.start Nothing Provider.Claude Prompt.defaultOptions)
          "is addition commutative?"
      events <- reverse <$> readIORef seen
      assertEqual
        "findings"
        ["checked ∀ a b : Nat, a + b = b + a", "unchecked ∀ n : Nat, ∃ k : Nat, n = 2 * k"]
        [ shown
        | Event.Verification activity <- events
        , Just shown <-
            [ case activity of
                Activity.Checked {statement} -> Just ("checked " <> statement)
                Activity.Unchecked {statement} -> Just ("unchecked " <> statement)
                _ -> Nothing
            ]
        ]
  , testCase "a claim is verified end to end with a scripted agent" $ do
      agent <-
        scripted
          [ fenced "∀ a b : Nat, a + b = b + a"
          , fenced "intro a b\nrfl"
          , fenced "intro a b\nomega"
          ]
      (_, outcome) <-
        VerifyClaim.run
          agent
          (LeanCheck.verifier lean)
          approving
          (Conversation.start Nothing Provider.Claude Prompt.defaultOptions)
          (ok (Claim.validate "addition of natural numbers is commutative"))
      case outcome of
        Verification.Proved {proof} ->
          assertEqual "the second proof was accepted" "intro a b\nomega" (Proof.toText proof)
        other -> assertFailure ("unexpected outcome " <> show other)
  ]

libraryTests :: FilePath -> LeanCheck -> [TestTree]
libraryTests directory lean =
  [ testCase "a statement about real numbers is well formed" $ do
      result <- check lean (wellFormed "∀ x : ℝ, 0 ≤ x ^ 2")
      assertEqual "errors" [] (Policy.screen result)
  , testCase "a proof that needs the library is verified" $ do
      result <- check lean (holds "∀ x : ℝ, 0 ≤ x ^ 2" "intro x\npositivity")
      assertEqual
        "verdict"
        Verdict.Verified {axioms = ["propext", "Classical.choice", "Quot.sound"]}
        (Policy.judge result)
  , testCase "a failing library tactic is located in the proof" $ do
      result <- check lean (holds "∀ x : ℝ, 0 ≤ x ^ 2" "intro x\nomega")
      assertEqual
        "positions"
        [(Diagnostic.Failure, 2, 0)]
        [(found.severity, found.line, found.column) | found <- Report.failures result]
  , testCase "trusting the compiler is not an approved axiom" $ do
      result <- check lean (holds "(2 : Nat) ^ 10 = 1024" "decide +native")
      assertBool "rejected" (Policy.judge result /= Verdict.Verified {axioms = []})
      case Policy.judge result of
        Verdict.Verified {} -> assertFailure "a compiler-trusting proof was verified"
        Verdict.Rejected _ -> pure ()
  , testCase "the rest of the project stays hidden from a confined check" $ do
      let probe =
            "#eval (IO.FS.readFile "
              <> Text.pack (show (directory </> "lean-toolchain"))
              <> " : IO String)\n"
      diagnostics <- ok <$> LeanCheck.elaborate lean probe
      case LeanCheck.isolation lean of
        LeanCheck.Confined ->
          assertBool
            "the read fails"
            (any (\found -> found.severity == Diagnostic.Failure) diagnostics)
        LeanCheck.Unconfined reason -> Text.putStrLn ("    not confined: " <> reason)
  ]

withLibrary :: FilePath -> IO [TestTree]
withLibrary root = do
  chosen <- lookupEnv "HASKELL_AGENT_LEAN_PROJECT"
  case chosen of
    Nothing -> [] <$ Text.putStrLn "library tests skipped: HASKELL_AGENT_LEAN_PROJECT is not set"
    Just directory -> do
      prepared <-
        LeanCheck.prepare
          ( LeanCheck.withProject
              directory
              (admitted (Library.parse "Mathlib"))
              (LeanCheck.defaultSettings root)
          )
      case prepared of
        Left failure -> [] <$ Text.putStrLn ("library tests skipped: " <> Error.toMessage failure)
        Right lean -> pure [testGroup "library" (libraryTests directory lean)]

main :: IO ()
main = do
  root <- freshRoot
  prepared <- LeanCheck.prepare (LeanCheck.defaultSettings root)
  case prepared of
    Left failure -> Text.putStrLn ("skipped: " <> Error.toMessage failure)
    Right lean -> do
      Text.putStrLn ("isolation: " <> Text.pack (show (LeanCheck.isolation lean)))
      library <- withLibrary root
      defaultMain
        (localOption (NumThreads 1) (testGroup "real lean" (tests lean root <> library)))
