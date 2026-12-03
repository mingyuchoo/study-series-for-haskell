module CheckedTurnTest (tests) where

import Application.Contexts.TakeCheckedTurn qualified as TakeCheckedTurn
import Application.Roles.Agent (Agent (Agent))
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Application.Roles.Verifier (Verifier (Verifier))
import Application.Roles.Verifier qualified as Verifier
import Chat.Completion (Completion (Completion))
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider qualified as Provider
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Inquiry (Inquiry)
import Reasoning.Report (Report (Report))
import Reasoning.Report qualified as Report
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

data Result = Result
  { outcome :: Either Error (Conversation, Completion)
  , prompts :: [Prompt]
  , inquiries :: [Inquiry]
  , events :: [Text]
  }

display :: Event -> Text
display = \case
  Event.Verification Activity.Progress {attempt, limit} ->
    Text.pack ("checking " <> show attempt <> "/" <> show limit)
  Event.Verification Activity.Checked {statement} -> "checked " <> statement
  Event.Verification Activity.Unchecked {statement} -> "unchecked " <> statement
  Event.Status message -> "status " <> message
  _ -> "other"

play :: Maybe Text -> Either Error Text -> [Either Error Report] -> IO Result
play systemPrompt reply reports = do
  prompts <- newIORef []
  inquiries <- newIORef []
  events <- newIORef []
  remaining <- newIORef reports
  let agent =
        Agent
          { provider = Provider.Claude
          , prompt = \prompt _ -> do
              modifyIORef' prompts (prompt :)
              pure ((\text -> Completion {sessionId = "s1", text}) <$> reply)
          }
      verifier =
        Verifier
          { name = "scripted"
          , libraries = []
          , check = \inquiry -> do
              modifyIORef' inquiries (inquiry :)
              atomicModifyIORef' remaining $ \case
                [] -> ([], Left (Error.InvalidInput "the script ran out"))
                first : rest -> (rest, first)
          }
      operator =
        Operator
          { emit = \event -> modifyIORef' events (event :)
          , respond = const (pure Interaction.Deny)
          }
      options = Prompt.defaultOptions {Prompt.systemPrompt}
  outcome <-
    TakeCheckedTurn.run
      agent
      verifier
      operator
      (Conversation.start Nothing Provider.Claude options)
      "is addition commutative?"
  (Result outcome . reverse <$> readIORef prompts)
    <*> (reverse <$> readIORef inquiries)
    <*> (map display . reverse <$> readIORef events)

accepted :: Either Error Report
accepted = Right Report {diagnostics = [], axioms = Just ["propext"]}

placeholder :: Either Error Report
placeholder = Right Report {diagnostics = [], axioms = Just ["sorryAx"]}

claimed :: Text -> Text -> Text
claimed statement proof = "```claim\n" <> statement <> "\n:= by\n" <> proof <> "\n```\n"

instructionOf :: Result -> Text
instructionOf result = case result.prompts of
  [prompt] -> fromMaybe "" prompt.options.systemPrompt
  _ -> ""

tests :: [TestTree]
tests =
  [ testCase "the turn carries the claim instruction without changing the conversation" $ do
      result <- play Nothing (Right "Paris.") []
      assertBool "instruction" ("labelled claim" `Text.isInfixOf` instructionOf result)
      assertEqual "message" ["is addition commutative?"] (map (.text) result.prompts)
      case result.outcome of
        Right (conversation, completion) -> do
          assertEqual "reply" "Paris." completion.text
          assertEqual "session" (Just "s1") (Conversation.sessionId conversation)
          assertEqual "options" Nothing (Conversation.options conversation).systemPrompt
        Left failure -> assertFailure (show failure)
      assertEqual "nothing checked" ([], []) (result.inquiries, result.events)
  , testCase "a custom system prompt is kept in front of the instruction" $ do
      result <- play (Just "Be brief.") (Right "ok") []
      assertBool "custom first" ("Be brief.\n\n" `Text.isPrefixOf` instructionOf result)
      assertBool "instruction" ("labelled claim" `Text.isInfixOf` instructionOf result)
  , testCase "each claim in the reply is checked and reported in order" $ do
      result <-
        play
          Nothing
          (Right ("Yes.\n" <> claimed "1 + 1 = 2" "rfl" <> claimed "2 + 2 = 5" "rfl"))
          [accepted, placeholder]
      assertEqual "inquiries" 2 (length result.inquiries)
      assertEqual
        "events"
        ["checking 1/2", "checked 1 + 1 = 2", "checking 2/2", "unchecked 2 + 2 = 5"]
        result.events
  , testCase "a claim the policy refuses is reported without asking the verifier" $ do
      result <-
        play Nothing (Right (claimed "1 = 2" "sorry" <> claimed "1 = 1" "rfl")) [accepted]
      assertEqual "inquiries" 1 (length result.inquiries)
      assertEqual "events" ["unchecked 1 = 2", "checking 2/2", "checked 1 = 1"] result.events
  , testCase "a verifier failure stops the checks but keeps the answer" $ do
      result <-
        play
          Nothing
          (Right (claimed "1 = 1" "rfl" <> claimed "2 = 2" "rfl"))
          [Left (Error.VerifierNotFound "lean")]
      assertEqual "inquiries" 1 (length result.inquiries)
      assertEqual "events" 2 (length result.events)
      assertBool
        "status"
        (any ("status The claims were not checked" `Text.isPrefixOf`) result.events)
      assertBool "answer kept" (either (const False) (const True) result.outcome)
  , testCase "a failed turn checks nothing" $ do
      result <- play Nothing (Left (Error.TurnFailed "boom")) [accepted]
      assertEqual "inquiries" 0 (length result.inquiries)
      assertBool "failure" (either (const True) (const False) result.outcome)
  ]
