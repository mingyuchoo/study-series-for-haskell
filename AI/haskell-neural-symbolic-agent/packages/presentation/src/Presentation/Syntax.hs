module Presentation.Syntax
  ( State
  , start
  , baseStyle
  , highlight
  ) where

import Chat.ReplyFormat (ReplyFormat)
import Chat.ReplyFormat qualified as ReplyFormat
import Data.Bifunctor (first)
import Data.Text (Text)
import Presentation.Highlight (Span, Style)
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

highlight :: State -> Text -> (State, [Span])
highlight = \case
  Markdown state -> first Markdown . Markdown.highlight state
  Org state -> first Org . Org.highlight state
