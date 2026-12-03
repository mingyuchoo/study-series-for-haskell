module Application.Contexts.VerifyClaim
  ( run
  ) where

import Application.Contexts.TakeTurn qualified as TakeTurn
import Application.Roles.Agent (Agent)
import Application.Roles.Operator (Operator (Operator))
import Application.Roles.Operator qualified as Operator
import Application.Roles.Verifier (Verifier)
import Application.Roles.Verifier qualified as Verifier
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Interaction qualified as Interaction
import Data.Foldable (traverse_)
import Data.Text (Text)
import Kernel.Event (Event)
import Kernel.Event qualified as Event
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Definitions qualified as Definitions
import Reasoning.Inquiry (Inquiry)
import Reasoning.Statement (Statement)
import Reasoning.Statement qualified as Statement
import Reasoning.Verification (Outcome)
import Reasoning.Verification qualified as Verification

declined :: Text
declined = "Declined a request from the agent: verification turns do not use tools."

unassisted :: (Applicative m) => Operator m -> Operator m
unassisted operator =
  Operator
    { emit = operator.emit
    , respond = const (Interaction.Deny <$ operator.emit (Event.Status declined))
    }

draft
  :: (Monad m)
  => Agent m
  -> Operator m
  -> Conversation
  -> Text
  -> m (Conversation, Verification.Signal)
draft agent operator conversation request =
  either
    (\failure -> (conversation, Verification.Broke failure))
    (\(continued, completion) -> (continued, Verification.Drafted completion.text))
    <$> TakeTurn.run agent (unassisted operator) conversation request

inspect :: (Functor m) => Verifier m -> Inquiry -> m Verification.Signal
inspect verifier inquiry = either Verification.Broke Verification.Checked <$> verifier.check inquiry

verdict :: Interaction.Response -> Verification.Signal
verdict = \case
  Interaction.Allow -> Verification.Approved
  Interaction.Deny -> Verification.Declined
  Interaction.Answers _ -> Verification.Declined
  Interaction.Cancelled -> Verification.Declined

confirm :: (Functor m) => Operator m -> Claim -> Statement -> m Verification.Signal
confirm operator claim statement =
  verdict
    <$> operator.respond
      Interaction.StatementApproval
        { claim = Claim.toText claim
        , definitions = Definitions.toText <$> Statement.definitions statement
        , statement = Statement.toText statement
        }

announce :: (Applicative m) => Operator m -> [Event] -> m ()
announce operator = traverse_ operator.emit

run
  :: (Monad m)
  => Agent m
  -> Verifier m
  -> Operator m
  -> Conversation
  -> Claim
  -> m (Conversation, Outcome)
run agent verifier operator conversation claim = enter conversation (Verification.start claim)
  where
    enter current (state, events) = announce operator events >> pursue current state
    advance current state signal = enter current (Verification.step state signal)
    pursue current state = case Verification.need verifier.libraries state of
      Verification.Draft request -> do
        (continued, signal) <- draft agent operator current request
        advance continued state signal
      Verification.Check inquiry -> inspect verifier inquiry >>= advance current state
      Verification.Confirm {claim = asked, statement} ->
        confirm operator asked statement >>= advance current state
      Verification.Done outcome -> pure (current, outcome)
