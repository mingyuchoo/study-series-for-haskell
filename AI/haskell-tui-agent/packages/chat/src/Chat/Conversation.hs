module Chat.Conversation
  ( Exchange (..)
  , Conversation
  , start
  , provider
  , options
  , sessionId
  , turns
  , prompt
  , record
  , reset
  , withModel
  , withOptions
  ) where

import Chat.Completion (Completion (..))
import Chat.Prompt (Prompt)
import Chat.Prompt qualified as Prompt
import Data.Text (Text)
import Kernel.Provider (Provider)

data Exchange = Exchange
  { user :: Text
  , assistant :: Text
  }
  deriving stock (Eq, Show)

data Conversation = Conversation
  { provider :: Provider
  , options :: Prompt.Options
  , sessionId :: Maybe Text
  , recentTurns :: [Exchange]
  }
  deriving stock (Eq, Show)

start :: Maybe Text -> Provider -> Prompt.Options -> Conversation
start session selected chosen =
  Conversation
    { provider = selected
    , options = chosen
    , sessionId = session
    , recentTurns = []
    }

provider :: Conversation -> Provider
provider conversation = conversation.provider

options :: Conversation -> Prompt.Options
options conversation = conversation.options

sessionId :: Conversation -> Maybe Text
sessionId conversation = conversation.sessionId

turns :: Conversation -> [Exchange]
turns conversation = reverse conversation.recentTurns

prompt :: Conversation -> Text -> Prompt
prompt conversation text =
  Prompt.Prompt
    { text
    , sessionId = conversation.sessionId
    , options = conversation.options
    }

record :: Conversation -> Text -> Completion -> Conversation
record conversation user completion =
  conversation
    { sessionId = Just completion.sessionId
    , recentTurns = Exchange {user, assistant = completion.text} : conversation.recentTurns
    }

reset :: Conversation -> Conversation
reset conversation = conversation {sessionId = Nothing, recentTurns = []}

withModel :: Conversation -> Maybe Text -> Conversation
withModel conversation model =
  conversation {options = conversation.options {Prompt.model = model}}

withOptions :: Conversation -> Prompt.Options -> Conversation
withOptions conversation chosen = conversation {options = chosen}
