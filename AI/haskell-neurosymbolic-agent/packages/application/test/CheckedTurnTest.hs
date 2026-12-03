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
  , texts :: Int
  , answers :: [Interaction.Response]
  }

display :: Event -> Text
display = \case
  Event.Verification Activity.Progress {stage = Activity.Eliciting} -> "asking"
  Event.Verification Activity.Progress {attempt, limit} ->
    Text.pack ("checking " <> show attempt <> "/" <> show limit)
  Event.Verification Activity.Checked {statement} -> "checked " <> statement
  Event.Verification Activity.Unchecked {statement} -> "unchecked " <> statement
  Event.Status message -> "status " <> message
  _ -> "other"

play :: Maybe Text -> Either Error Text -> [Either Error Report] -> IO Result
play systemPrompt reply = playAsking False systemPrompt [reply]

playAsking
  :: Bool -> Maybe Text -> [Either Error Text] -> [Either Error Report] -> IO Result
playAsking asking systemPrompt replies reports = do
  prompts <- newIORef []
  inquiries <- newIORef []
  answers <- newIORef []
  events <- newIORef []
  remaining <- newIORef reports
  scripted <- newIORef replies
  texts <- newIORef (0 :: Int)
  let agent =
        Agent
          { provider = Provider.Claude
          , prompt = \prompt listener -> do
              modifyIORef' prompts (prompt :)
              count <- length <$> readIORef prompts
              listener.emit (Event.Text "…")
              denied <- listener.respond Interaction.FileChangeApproval {reason = Nothing}
              modifyIORef' answers (denied :)
              reply <-
                atomicModifyIORef' scripted $ \case
                  [] -> ([], Left (Error.InvalidInput "the script ran out"))
                  first : rest -> (rest, first)
              pure ((\text -> Completion {sessionId = "s" <> Text.pack (show count), text}) <$> reply)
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
          { emit = \case
              Event.Text _ -> modifyIORef' texts (+ 1)
              event -> modifyIORef' events (event :)
          , respond = const (pure Interaction.Allow)
          }
      options = Prompt.defaultOptions {Prompt.systemPrompt}
  outcome <-
    TakeCheckedTurn.run
      asking
      agent
      verifier
      operator
      (Conversation.start Nothing Provider.Claude options)
      "is addition commutative?"
  (Result outcome . reverse <$> readIORef prompts)
    <*> (reverse <$> readIORef inquiries)
    <*> (map display . reverse <$> readIORef events)
    <*> readIORef texts
    <*> (reverse <$> readIORef answers)

accepted :: Either Error Report
accepted = Right Report {diagnostics = [], axioms = Just ["propext"]}

placeholder :: Either Error Report
placeholder = Right Report {diagnostics = [], axioms = Just ["sorryAx"]}

claimed :: Text -> Text -> Text
claimed statement proof = "```claim\n" <> statement <> "\n:= by\n" <> proof <> "\n```\n"

instructionOf :: Result -> Text
instructionOf result = case result.prompts of
  prompt : _ -> fromMaybe "" prompt.options.systemPrompt
  [] -> ""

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
  , testCase "an answer without claims is asked for them and the reply is checked quietly" $ do
      result <-
        playAsking
          True
          Nothing
          [Right "Yes, always.", Right (claimed "1 + 1 = 2" "rfl")]
          [accepted]
      assertEqual "turns" 2 (length result.prompts)
      assertBool
        "the second turn asks for claims in the same session"
        ( case result.prompts of
            [_, second] ->
              "had no fenced code block labelled claim" `Text.isInfixOf` second.text
                && second.sessionId == Just "s1"
            _ -> False
        )
      assertEqual "events" ["asking", "checking 1/1", "checked 1 + 1 = 2"] result.events
      assertEqual "only the answer is shown as text" 1 result.texts
      assertEqual
        "the first turn may ask the user, the second is declined"
        [Interaction.Allow, Interaction.Deny]
        result.answers
      case result.outcome of
        Right (conversation, completion) -> do
          assertEqual "the answer is the first reply" "Yes, always." completion.text
          assertEqual "latest session" (Just "s2") (Conversation.sessionId conversation)
        Left failure -> assertFailure (show failure)
  , testCase "an answer that already has claims is not asked again" $ do
      result <- playAsking True Nothing [Right (claimed "1 = 1" "rfl")] [accepted]
      assertEqual "turns" 1 (length result.prompts)
      assertEqual "events" ["checking 1/1", "checked 1 = 1"] result.events
  , testCase "a reply of none checks nothing" $ do
      result <- playAsking True Nothing [Right "Paris.", Right "none"] []
      assertEqual "turns" 2 (length result.prompts)
      assertEqual "events" ["asking"] result.events
      assertEqual "inquiries" 0 (length result.inquiries)
  , testCase "a failed follow-up keeps the answer and its session" $ do
      result <- playAsking True Nothing [Right "Paris.", Left (Error.TurnFailed "boom")] []
      assertBool
        "status"
        (any ("status The claims were not asked for" `Text.isPrefixOf`) result.events)
      case result.outcome of
        Right (conversation, completion) -> do
          assertEqual "answer" "Paris." completion.text
          assertEqual "session" (Just "s1") (Conversation.sessionId conversation)
        Left failure -> assertFailure (show failure)
  , testCase "without asking, an answer without claims takes one turn" $ do
      result <-
        playAsking False Nothing [Right "Paris.", Right (claimed "1 = 1" "rfl")] [accepted]
      assertEqual "turns" 1 (length result.prompts)
      assertEqual "events" [] result.events
  , testCase "a failed turn checks nothing" $ do
      result <- play Nothing (Left (Error.TurnFailed "boom")) [accepted]
      assertEqual "inquiries" 0 (length result.inquiries)
      assertBool "failure" (either (const True) (const False) result.outcome)
  ]
