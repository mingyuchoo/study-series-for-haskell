module Presentation.Syntax
  ( Mode (..)
  , State
  , start
  , baseStyle
  , isPending
  , highlight
  , step
  , flush
  ) where

import Chat.ReplyFormat (ReplyFormat)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Bifunctor (first)
import Data.Text (Text)
import Presentation.Highlight (Block, Mode (..), Span, Style)
import Presentation.Markdown qualified as Markdown
import Presentation.Org qualified as Org

data State
  = Markdown Markdown.State
  | Org Org.State
  deriving stock (Eq, Show)

start :: ReplyFormat -> State
start = \case
  ReplyFormat.Markdown -> Markdown Markdown.start
  ReplyFormat.Org -> Org Org.start

baseStyle :: State -> Style
baseStyle = \case
  Markdown state -> Markdown.baseStyle state
  Org state -> Org.baseStyle state

isPending :: State -> Bool
isPending = \case
  Markdown state -> Markdown.isPending state
  Org state -> Org.isPending state

highlight :: State -> Text -> (State, [Span])
highlight = \case
  Markdown state -> first Markdown . Markdown.highlight state
  Org state -> first Org . Org.highlight state

step :: Mode -> State -> Text -> (State, [Block])
step mode = \case
  Markdown state -> first Markdown . Markdown.step mode state
  Org state -> first Org . Org.step mode state

flush :: Mode -> State -> [Block]
flush mode = \case
  Markdown state -> Markdown.flush mode state
  Org state -> Org.flush mode state
