module Application.Contexts.TakeCheckedTurn
  ( run
  ) where

import Application.Contexts.TakeTurn qualified as TakeTurn
import Application.Roles.Agent (Agent)
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Application.Roles.Verifier (Verifier)
import Application.Roles.Verifier qualified as Verifier
import Chat.Completion (Completion)
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Interaction qualified as Interaction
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

quiet :: (Applicative m) => Operator m -> Operator m
quiet operator =
  Operator
    { emit = \case
        Event.Text _ -> pure ()
        Event.Tool _ -> pure ()
        event -> operator.emit event
    , respond = const (pure Interaction.Deny)
    }

elicit
  :: (Monad m)
  => Agent m
  -> Verifier m
  -> Operator m
  -> Conversation
  -> m (Conversation, [Assertion])
elicit agent verifier operator conversation = do
  operator.emit
    ( Event.Verification
        Activity.Progress {stage = Activity.Eliciting, attempt = 1, limit = 1}
    )
  answered <-
    TakeTurn.ask
      agent
      (quiet operator)
      ( instructed
          (Audit.instruction verifier.libraries)
          (Conversation.prompt conversation request)
      )
  case answered of
    Left failure ->
      (conversation, [])
        <$ operator.emit
          (Event.Status ("The claims were not asked for: " <> Error.toMessage failure))
    Right completion ->
      pure
        ( Conversation.record conversation request completion
        , Audit.assertions completion.text
        )
  where
    request = Audit.inquiry verifier.libraries

run
  :: (Monad m)
  => Bool
  -> Agent m
  -> Verifier m
  -> Operator m
  -> Conversation
  -> Text
  -> m (Either Error (Conversation, Completion))
run asking agent verifier operator conversation text = do
  answered <-
    TakeTurn.ask
      agent
      operator
      (instructed (Audit.instruction verifier.libraries) (Conversation.prompt conversation text))
  case answered of
    Left failure -> pure (Left failure)
    Right completion -> do
      let recorded = Conversation.record conversation text completion
          stated = Audit.assertions completion.text
      (continued, found) <-
        if asking && null stated
          then elicit agent verifier operator recorded
          else pure (recorded, stated)
      inspect verifier operator (length found) (zip [1 ..] found)
      pure (Right (continued, completion))
