module ChatTest (tests) where

import Application.Roles.Agent (Agent)
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Chat.Completion (Completion)
import Chat.Completion qualified as Completion
import Chat.Interaction qualified as Interaction
import Chat.Prompt (Prompt (Prompt))
import Chat.Prompt qualified as Prompt
import Data.Aeson (Value (String))
import Data.ByteString qualified as ByteString
import Data.Either (isRight)
import Data.Foldable (for_)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (isPrefixOf)
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text (Text)
import Fixture qualified
import Infrastructure.AntigravityChat qualified as AntigravityChat
import Infrastructure.ClaudeChat qualified as ClaudeChat
import Infrastructure.CodexChat qualified as CodexChat
import Infrastructure.Parallel (Parallel)
import Infrastructure.Parallel qualified as Parallel
import Infrastructure.Profile qualified as Profile
import Infrastructure.RuntimeContext (RuntimeContext)
import Infrastructure.RuntimeContext qualified as RuntimeContext
import Infrastructure.SystemPrompt qualified as SystemPrompt
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity qualified as ToolActivity
import Protocol.JsonAccess qualified as Json
import Support qualified
import System.Directory (listDirectory)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

data Turn = Turn
  { result :: Either Error Completion
  , events :: [Text]
  , asked :: [Interaction.Request]
  }

showEvent :: Event -> Maybe Text
showEvent = \case
  Event.Session session -> Just ("session " <> session)
  Event.Text text -> Just ("text " <> text)
  Event.Tool tool -> Just ("tool " <> fromMaybe "-" tool.name <> " " <> status tool.status)
  Event.Status message -> Just ("status " <> message)
  Event.Authorization {} -> Nothing
  Event.Verification _ -> Nothing
  where
    status = \case
      ToolActivity.Pending -> "pending"
      ToolActivity.Running -> "running"
      ToolActivity.Completed -> "completed"
      ToolActivity.Failed -> "failed"

runWith :: Agent IO -> Maybe Text -> Maybe Text -> Interaction.Response -> IO Turn
runWith agent sessionId model response = do
  events <- newIORef []
  asked <- newIORef []
  let handler =
        Operator
          { emit = \event -> for_ (showEvent event) (\line -> modifyIORef' events (line :))
          , respond = \request -> modifyIORef' asked (request :) >> pure response
          }
  result <-
    agent.prompt
      Prompt
        { text = "hello"
        , sessionId
        , options = Prompt.defaultOptions {Prompt.model = model}
        }
      handler
  seen <- readIORef events
  requests <- readIORef asked
  pure Turn {result, events = reverse seen, asked = reverse requests}

run :: Agent IO -> Interaction.Response -> IO Turn
run agent = runWith agent Nothing Nothing

completion :: Either Error Completion -> (Text, Text)
completion = \case
  Right completed -> (completed.sessionId, completed.text)
  Left failure -> ("error", Error.toMessage failure)

signedIn :: Parallel -> Provider -> String -> IO RuntimeContext
signedIn parallel provider name = do
  context <- Support.contextWith parallel provider name
  Support.signIn context
  pure context

claudeWith :: Parallel -> String -> IO (RuntimeContext, Agent IO)
claudeWith parallel name = do
  context <- signedIn parallel Provider.Claude name
  pure (context, ClaudeChat.make context)

codexWith :: Parallel -> String -> IO (RuntimeContext, Agent IO)
codexWith parallel name = do
  context <- signedIn parallel Provider.Codex name
  pure (context, CodexChat.make context)

claude :: String -> IO (RuntimeContext, Agent IO)
claude = claudeWith Parallel.sequential

codex :: String -> IO (RuntimeContext, Agent IO)
codex = codexWith Parallel.sequential

antigravity :: String -> IO (RuntimeContext, Agent IO)
antigravity name = do
  context <- signedIn Parallel.sequential Provider.Antigravity name
  pure (context, AntigravityChat.make context)

follows :: Text -> Text -> [Text] -> Bool
follows flag value arguments = (flag, value) `elem` zip arguments (drop 1 arguments)

isInvalidInput :: Error -> Bool
isInvalidInput = \case
  Error.InvalidInput _ -> True
  _ -> False

strings :: Value -> [Text]
strings = mapMaybe Json.string . fromMaybe [] . Json.list

tests :: [TestTree]
tests =
  [ testCase "Antigravity turn streams and asks" $ do
      (context, chat) <- antigravity "agy-turn"
      turn <- run chat Interaction.Allow
      outcome <- Support.recorded context "outcome"
      session <- Support.recorded context "session"
      assertEqual "completion" ("agy-session", "Hello 세계") (completion turn.result)
      assertEqual
        "events"
        [ "session agy-session"
        , "tool ls running"
        , "tool ls completed"
        , "text Hello "
        , "text 세계"
        ]
        turn.events
      assertEqual "asked once" 1 (length turn.asked)
      assertEqual "outcome" (Fixture.parse "{'jsonrpc':'2.0','option':'allow'}") outcome
      assertEqual "session method" (String "session/new") (Json.member "method" session)
  , testCase "Antigravity denial, resume and model" $ do
      (context, chat) <- antigravity "agy-deny"
      turn <- runWith chat (Just "agy-session") (Just "gemini-test") Interaction.Deny
      outcome <- Support.recorded context "outcome"
      session <- Support.recorded context "session"
      model <- Support.recorded context "model"
      mode <- Support.recorded context "mode"
      assertBool "completed" (isRight turn.result)
      assertEqual "option" (String "deny") (Json.member "option" outcome)
      assertBool "tool failed" ("tool ls failed" `elem` turn.events)
      assertEqual "session method" (String "session/resume") (Json.member "method" session)
      assertEqual
        "session id"
        (String "agy-session")
        (Json.path ["params", "sessionId"] session)
      assertEqual "model" (String "gemini-test") (Json.member "modelId" model)
      assertEqual "mode" (String "default") (Json.member "modeId" mode)
  , testCase "Antigravity failure is reported" . Support.withScenario "turn-failed" $ do
      (_, chat) <- antigravity "agy-failed"
      turn <- run chat Interaction.Allow
      Support.checkError
        "failed"
        (Error.TurnFailed "Antigravity turn stopped: refusal")
        turn.result
  , testCase "signed-out Antigravity does not start" $ do
      context <- Support.context Provider.Antigravity "agy-signed-out"
      turn <- run (AntigravityChat.make context) Interaction.Allow
      Support.checkError "signed out" (Error.SignedOut Provider.Antigravity) turn.result
      assertEqual "events" [] turn.events
  , testCase "turns decode on worker threads" $ do
      let parallel = Parallel.create 0 3
      (_, claudeChat) <- claudeWith parallel "claude-pool"
      claudeTurn <- run claudeChat Interaction.Allow
      (_, codexChat) <- codexWith parallel "codex-pool"
      codexTurn <- run codexChat Interaction.Allow
      assertEqual "claude" ("claude-session", "Hello 세계") (completion claudeTurn.result)
      assertEqual "claude events" 6 (length claudeTurn.events)
      assertEqual "codex" ("codex-session", "Hello 세계") (completion codexTurn.result)
      assertEqual "codex asked" 1 (length codexTurn.asked)
  , testCase "Claude turn streams and asks" $ do
      (context, chat) <- claude "claude-turn"
      turn <- run chat Interaction.Allow
      permission <- Support.recorded context "permission"
      user <- Support.recorded context "user"
      assertEqual "completion" ("claude-session", "Hello 세계") (completion turn.result)
      assertEqual
        "events"
        [ "session claude-session"
        , "tool Bash pending"
        , "tool Bash running"
        , "tool - completed"
        , "text Hello "
        , "text 세계"
        ]
        turn.events
      assertEqual "asked once" 1 (length turn.asked)
      assertEqual "permission" (String "allow") permission
      assertEqual "user message" (String "hello") user
  , testCase "Claude denial is sent" $ do
      (context, chat) <- claude "claude-deny"
      turn <- run chat Interaction.Deny
      permission <- Support.recorded context "permission"
      assertBool "completed" (isRight turn.result)
      assertEqual "permission" (String "deny") permission
      assertBool "tool failed" ("tool - failed" `elem` turn.events)
  , testCase "Claude resume arguments and cleanup" $ do
      (context, chat) <- claude "claude-resume"
      _ <- runWith chat (Just "claude-session") (Just "opus") Interaction.Allow
      arguments <- strings <$> Support.recorded context "arguments"
      leftovers <- filter ("mcp-" `isPrefixOf`) <$> listDirectory (Profile.home context.profile)
      assertBool "resume" (follows "--resume" "claude-session" arguments)
      assertBool "model" (follows "--model" "opus" arguments)
      assertEqual "temporary MCP config removed" [] leftovers
  , testCase "profile system prompt reaches every runtime" $ do
      let configure context =
            writeFile (SystemPrompt.path context.profile) "\n- Answer in Korean.\n"
      (claudeContext, claudeChat) <- claude "claude-system-prompt"
      configure claudeContext
      claudeTurn <- run claudeChat Interaction.Allow
      arguments <- strings <$> Support.recorded claudeContext "arguments"
      assertBool "claude completed" (isRight claudeTurn.result)
      assertBool
        "claude argument"
        ("--append-system-prompt=- Answer in Korean." `elem` arguments)
      (codexContext, codexChat) <- codex "codex-system-prompt"
      configure codexContext
      codexTurn <- run codexChat Interaction.Allow
      thread <- Support.recorded codexContext "thread"
      assertBool "codex completed" (isRight codexTurn.result)
      assertEqual
        "codex instructions"
        (String "- Answer in Korean.")
        (Json.path ["params", "developerInstructions"] thread)
      (agyContext, agyChat) <- antigravity "agy-system-prompt"
      configure agyContext
      agyTurn <- run agyChat Interaction.Allow
      sent <- Support.recorded agyContext "prompt"
      assertBool "antigravity completed" (isRight agyTurn.result)
      assertEqual
        "antigravity framed message"
        (Just "<system-instructions>\n- Answer in Korean.\n</system-instructions>\n\nhello")
        ( Json.string . Json.member "text"
            =<< (listToMaybe =<< Json.list (Json.member "prompt" sent))
        )
  , testCase "invalid system prompt stops the turn before the runtime starts" $ do
      (context, chat) <- claude "claude-bad-system-prompt"
      ByteString.writeFile (SystemPrompt.path context.profile) "\xff\xfe"
      turn <- run chat Interaction.Allow
      assertBool "rejected" (either isInvalidInput (const False) turn.result)
      assertEqual "events" [] turn.events
  , testCase "Claude failure is reported" . Support.withScenario "failed" $ do
      (_, chat) <- claude "claude-failed"
      turn <- run chat Interaction.Allow
      Support.checkError "failed" (Error.TurnFailed "max turns") turn.result
  , testCase "Claude unstreamed result is text" . Support.withScenario "unstreamed" $ do
      (_, chat) <- claude "claude-unstreamed"
      turn <- run chat Interaction.Allow
      assertEqual "completion" ("claude-session", "Plain answer") (completion turn.result)
      assertEqual "events" ["session claude-session", "text Plain answer"] turn.events
  , testCase "signed-out Claude does not start" $ do
      context <- Support.context Provider.Claude "claude-signed-out"
      turn <- run (ClaudeChat.make context) Interaction.Allow
      Support.checkError "signed out" (Error.SignedOut Provider.Claude) turn.result
      assertEqual "events" [] turn.events
  , testCase "Codex turn streams and asks" $ do
      (context, chat) <- codex "codex-turn"
      turn <- run chat Interaction.Allow
      decision <- Support.recorded context "decision"
      thread <- Support.recorded context "thread"
      assertEqual "completion" ("codex-session", "Hello 세계") (completion turn.result)
      assertEqual
        "events"
        [ "session codex-session"
        , "tool ls running"
        , "tool ls completed"
        , "text Hello "
        , "text 세계"
        ]
        turn.events
      assertEqual "asked once" 1 (length turn.asked)
      assertEqual "decision" (String "accept") decision
      assertEqual "thread method" (String "thread/start") (Json.member "method" thread)
  , testCase "Codex denial and resume" $ do
      (context, chat) <- codex "codex-deny"
      turn <- runWith chat (Just "codex-session") Nothing Interaction.Deny
      decision <- Support.recorded context "decision"
      thread <- Support.recorded context "thread"
      assertBool "completed" (isRight turn.result)
      assertEqual "decision" (String "decline") decision
      assertBool "tool failed" ("tool ls failed" `elem` turn.events)
      assertEqual "thread method" (String "thread/resume") (Json.member "method" thread)
      assertEqual "thread id" (String "codex-session") (Json.path ["params", "threadId"] thread)
  , testCase "Codex failure is reported" . Support.withScenario "turn-failed" $ do
      (_, chat) <- codex "codex-failed"
      turn <- run chat Interaction.Allow
      Support.checkError "failed" (Error.TurnFailed "fixture failure") turn.result
  , testCase "signed-out Codex does not start" $ do
      context <- Support.context Provider.Codex "codex-signed-out"
      turn <- run (CodexChat.make context) Interaction.Allow
      Support.checkError "signed out" (Error.SignedOut Provider.Codex) turn.result
      assertEqual "events" [] turn.events
  ]
