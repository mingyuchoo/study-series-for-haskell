module ApprovalTest (tests) where

import Chat.Interaction (Question (Question))
import Chat.Interaction qualified as Interaction
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Approval qualified as Approval
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

question :: Bool -> [Text] -> Question
question multiSelect options = Question {id = "q", text = "Pick?", options, multiSelect}

tests :: [TestTree]
tests =
  [ testCase "decisions default to deny"
      $ for_
        [ ("y", Interaction.Allow)
        , (" YES ", Interaction.Allow)
        , ("", Interaction.Deny)
        , ("no", Interaction.Deny)
        , ("sure", Interaction.Deny)
        ]
      $ \(answer, expected) ->
        assertEqual (Text.unpack answer) expected (Approval.decision answer)
  , testCase "choices accept numbers or text" $ do
      let single = question False ["A", "B"]
          multiple = question True ["A", "B", "C"]
      assertEqual "number" ["B"] (Approval.choice single "2")
      assertEqual "single keeps first" ["A"] (Approval.choice single "1,2")
      assertEqual "multiple" ["A", "C"] (Approval.choice multiple "1, 3")
      assertEqual "out of range is text" ["7"] (Approval.choice single "7")
      assertEqual "zero is text" ["0"] (Approval.choice single "0")
      assertEqual "free text" ["Other idea"] (Approval.choice single " Other idea ")
      assertEqual "blank" [] (Approval.choice single "  ")
  , testCase "request descriptions" $ do
      assertEqual
        "command"
        ["Command request", "  command: ls", "  reason: list files"]
        ( Approval.describe
            Interaction.CommandApproval {command = Just "ls", reason = Just "list files"}
        )
      assertEqual
        "direction overrides and invisible characters are spelled out"
        ["Command request", "  command: ls <U+202E>; rm<U+200B> -rf"]
        ( Approval.describe
            Interaction.CommandApproval {command = Just "ls \x202e; rm\x200b -rf", reason = Nothing}
        )
      assertEqual
        "statement"
        [ "Statement to prove"
        , "  claim: n + 0 = n"
        , "  statement:"
        , "    ∀ n : Nat,"
        , "      n + 0 = n"
        ]
        ( Approval.describe
            Interaction.StatementApproval
              { claim = "n + 0 = n"
              , definitions = Nothing
              , statement = "∀ n : Nat,\n  n + 0 = n"
              }
        )
      let test =
            Interaction.PropertyApproval
              { claim = "mean is bounded"
              , invocation = "python3 haskell-agent-property.py"
              , program = "import calc\nprint(1)\n"
              }
      assertEqual
        "property test"
        [ "Property test to run"
        , "  claim: mean is bounded"
        , "  runs as you, without a sandbox: python3 haskell-agent-property.py"
        , "  program:"
        , "    import calc"
        , "    print(1)"
        ]
        (Approval.describe test)
      assertBool "asks about safety" (Text.isInfixOf "safe to run" (Approval.prompt test))
      assertEqual "confirmed" "Confirmed" (Approval.verdict test Interaction.Allow)
      assertEqual "declined" "Declined" (Approval.verdict test Interaction.Deny)
      let modelled =
            Interaction.StatementApproval
              { claim = "double doubles"
              , definitions = Just "def double (n : Nat) : Nat :=\n  n + n"
              , statement = "∀ n : Nat, double n = 2 * n"
              }
      assertEqual
        "definitions"
        [ "Statement to prove"
        , "  claim: double doubles"
        , "  definitions (the statement is about these, not your original code):"
        , "    def double (n : Nat) : Nat :="
        , "      n + n"
        , "  statement:"
        , "    ∀ n : Nat, double n = 2 * n"
        ]
        (Approval.describe modelled)
      assertBool
        "the question names the definitions"
        ("Do these definitions and this statement" `Text.isPrefixOf` Approval.prompt modelled)
      assertEqual "ordinary text is unchanged" "héllo 세계 😀" (Approval.reveal "héllo 세계 😀")
      assertEqual
        "subject"
        "tool Bash"
        (Approval.subject Interaction.ToolPermission {tool = "Bash", input = "{}"})
  ]
