module Chat.ReplyFormat
  ( ReplyFormat (..)
  , all
  , toText
  , ofText
  , instruction
  ) where

import Data.List (find)
import Data.Text (Text)
import Prelude hiding (all)

data ReplyFormat
  = Markdown
  | Org
  deriving stock (Eq, Show, Enum, Bounded)

all :: [ReplyFormat]
all = [minBound .. maxBound]

toText :: ReplyFormat -> Text
toText = \case
  Markdown -> "markdown"
  Org -> "org"

ofText :: Text -> Maybe ReplyFormat
ofText value = find (\format -> toText format == value) all

instruction :: ReplyFormat -> Maybe Text
instruction = \case
  Markdown -> Nothing
  Org ->
    Just
      "Write every reply in Emacs Org-mode syntax, never Markdown. \
      \Use leading asterisks for headings, *bold*, /italic/, _underline_, +strikethrough+, \
      \=verbatim= and ~code~ for inline markup, [[target][label]] for links, \
      \\"-\" or \"1.\" for list items, and #+begin_src LANGUAGE ... #+end_src for code blocks."
