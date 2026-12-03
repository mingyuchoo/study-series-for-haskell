module Application.Contexts.TestProperty
  ( run
  ) where

import Application.Contexts.TakeTurn qualified as TakeTurn
import Application.Roles.Agent (Agent)
import Application.Roles.Operator (Operator)
import Application.Roles.Operator qualified as Operator
import Application.Roles.Prober (Prober)
import Application.Roles.Prober qualified as Prober
import Chat.Completion qualified as Completion
import Chat.Conversation (Conversation)
import Chat.Interaction qualified as Interaction
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Event qualified as Event
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.PropertyTest (Program, Runner)
import Reasoning.PropertyTest qualified as PropertyTest

report :: Operator m -> VerificationActivity -> m ()
report operator = operator.emit . Event.Verification

progress :: Operator m -> Activity.Stage -> m ()
progress operator stage = report operator Activity.Progress {stage, attempt = 1, limit = 1}

untested :: Claim -> Activity.VerificationActivity
untested claim =
  Activity.Untested {claim = Claim.toText claim, reason = PropertyTest.missing, output = []}

probe :: (Monad m) => Prober m -> Operator m -> Runner -> Claim -> Program -> m ()
probe prober operator runner claim program = do
  progress operator Activity.Reviewing
  answered <-
    operator.respond
      Interaction.PropertyApproval
        { claim = Claim.toText claim
        , invocation = PropertyTest.runnerText runner
        , program = PropertyTest.programText program
        }
  case answered of
    Interaction.Allow -> do
      progress operator Activity.Probing
      finished <- prober.run runner program
      report operator $ case finished of
        Right result -> PropertyTest.verdict claim result
        Left failure ->
          Activity.Untested
            { claim = Claim.toText claim
            , reason = Error.toMessage failure
            , output = []
            }
    _ -> report operator Activity.Abandoned {statement = Claim.toText claim}

run
  :: (Monad m)
  => Agent m
  -> Prober m
  -> Operator m
  -> Conversation
  -> Runner
  -> Claim
  -> m (Either Error Conversation)
run agent prober operator conversation runner claim = do
  progress operator Activity.Composing
  answered <- TakeTurn.run agent operator conversation (PropertyTest.request runner claim)
  case answered of
    Left failure -> pure (Left failure)
    Right (continued, completion) ->
      Right continued <$ case PropertyTest.extract completion.text of
        Nothing -> report operator (untested claim)
        Just block -> case PropertyTest.admitProgram block of
          Left reason ->
            report
              operator
              Activity.Untested {claim = Claim.toText claim, reason, output = []}
          Right program -> probe prober operator runner claim program
