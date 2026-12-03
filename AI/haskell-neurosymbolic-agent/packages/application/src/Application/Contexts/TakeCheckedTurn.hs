module Application.Contexts.TakeCheckedTurn
  ( run
  ) where

import Application.Contexts.TakeTurn qualified as TakeTurn
import Application.Roles.Agent (Agent)
import Application.Roles.Operator (Operator)
import Application.Roles.Operator qualified as Operator
import Application.Roles.Verifier (Verifier)
import Application.Roles.Verifier qualified as Verifier
import Chat.Completion (Completion)
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Data.Text (Text)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Audit (Assertion)
import Reasoning.Audit qualified as Audit

instructed :: Text -> Prompt -> Prompt
instructed instruction prompt =
  prompt
    { Prompt.options =
        prompt.options
          { Prompt.systemPrompt =
              Just (maybe instruction (<> "\n\n" <> instruction) prompt.options.systemPrompt)
          }
    }

inspect :: (Monad m) => Verifier m -> Operator m -> Int -> [(Int, Assertion)] -> m ()
inspect verifier operator total = \case
  [] -> pure ()
  (position, assertion) : rest -> case Audit.examine assertion of
    Left refused -> report refused >> inspect verifier operator total rest
    Right (statement, inquiry) -> do
      report Activity.Progress {stage = Activity.Auditing, attempt = position, limit = total}
      checked <- verifier.check inquiry
      case checked of
        Left failure ->
          operator.emit
            (Event.Status ("The claims were not checked: " <> Error.toMessage failure))
        Right result ->
          report (Audit.finding statement result) >> inspect verifier operator total rest
  where
    report = operator.emit . Event.Verification

run
  :: (Monad m)
  => Agent m
  -> Verifier m
  -> Operator m
  -> Conversation
  -> Text
  -> m (Either Error (Conversation, Completion))
run agent verifier operator conversation text = do
  answered <-
    TakeTurn.ask
      agent
      operator
      (instructed (Audit.instruction verifier.libraries) (Conversation.prompt conversation text))
  case answered of
    Left failure -> pure (Left failure)
    Right completion -> do
      let found = Audit.assertions completion.text
      inspect verifier operator (length found) (zip [1 ..] found)
      pure (Right (Conversation.record conversation text completion, completion))
