module Application.Contexts.TakeTurn
  ( ask
  , run
  ) where

import Application.Roles.Agent (Agent)
import Application.Roles.Agent qualified as Agent
import Application.Roles.Operator (Operator)
import Chat.Completion (Completion)
import Chat.Conversation (Conversation)
import Chat.Conversation qualified as Conversation
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Data.Text (Text)
import Kernel.Error (Error)

answer :: Agent m -> Operator m -> Prompt -> m (Either Error Completion)
answer agent operator prompt = agent.prompt prompt operator

compose :: Conversation -> Text -> Prompt
compose = Conversation.prompt

remember :: Conversation -> Text -> Completion -> Conversation
remember = Conversation.record

ask :: (Applicative m) => Agent m -> Operator m -> Prompt -> m (Either Error Completion)
ask agent operator prompt =
  either (pure . Left) (answer agent operator) (Prompt.validate prompt)

run
  :: (Applicative m)
  => Agent m
  -> Operator m
  -> Conversation
  -> Text
  -> m (Either Error (Conversation, Completion))
run agent operator conversation text =
  fmap (\completion -> (remember conversation text completion, completion))
    <$> ask agent operator (compose conversation text)
