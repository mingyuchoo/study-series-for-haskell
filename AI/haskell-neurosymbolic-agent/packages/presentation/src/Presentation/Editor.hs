module Presentation.Editor
  ( Editor
  , empty
  , ofText
  , contents
  , isEmpty
  , beforeCursor
  , insert
  , backspace
  , delete
  , left
  , right
  , home
  , end
  , killToStart
  , killToEnd
  , killWord
  , wordLeft
  , wordRight
  , killWordLeft
  , killWordRight
  , transpose
  , yank
  , removed
  ) where

import Data.Char (isAlphaNum)
import Data.Text (Text)
import Data.Text qualified as Text

data Editor = Editor
  { before :: [Char]
  , after :: [Char]
  }
  deriving stock (Eq, Show)

empty :: Editor
empty = Editor {before = [], after = []}

ofText :: Text -> Editor
ofText text = Editor {before = reverse (Text.unpack text), after = []}

contents :: Editor -> Text
contents editor = Text.pack (reverse editor.before <> editor.after)

isEmpty :: Editor -> Bool
isEmpty editor = null editor.before && null editor.after

beforeCursor :: Editor -> Text
beforeCursor editor = Text.pack (reverse editor.before)

insert :: Editor -> Char -> Editor
insert editor character = editor {before = character : editor.before}

backspace :: Editor -> Editor
backspace editor = editor {before = drop 1 editor.before}

delete :: Editor -> Editor
delete editor = editor {after = drop 1 editor.after}

left :: Editor -> Editor
left editor = case editor.before of
  [] -> editor
  character : rest -> Editor {before = rest, after = character : editor.after}

right :: Editor -> Editor
right editor = case editor.after of
  [] -> editor
  character : rest -> Editor {before = character : editor.before, after = rest}

home :: Editor -> Editor
home editor = Editor {before = [], after = reverse editor.before <> editor.after}

end :: Editor -> Editor
end editor = Editor {before = reverse editor.after <> editor.before, after = []}

killToStart :: Editor -> Editor
killToStart editor = editor {before = []}

killToEnd :: Editor -> Editor
killToEnd editor = editor {after = []}

killWord :: Editor -> Editor
killWord editor =
  editor {before = dropWhile (/= ' ') (dropWhile (== ' ') editor.before)}

overWord :: [Char] -> ([Char], [Char])
overWord characters = (gap <> word, rest)
  where
    (gap, started) = break isAlphaNum characters
    (word, rest) = span isAlphaNum started

wordLeft :: Editor -> Editor
wordLeft editor = Editor {before = rest, after = reverse passed <> editor.after}
  where
    (passed, rest) = overWord editor.before

wordRight :: Editor -> Editor
wordRight editor = Editor {before = reverse passed <> editor.before, after = rest}
  where
    (passed, rest) = overWord editor.after

killWordLeft :: Editor -> Editor
killWordLeft editor = editor {before = snd (overWord editor.before)}

killWordRight :: Editor -> Editor
killWordRight editor = editor {after = snd (overWord editor.after)}

transpose :: Editor -> Editor
transpose editor = case (editor.before, editor.after) of
  (previous : earlier, next : later) -> Editor {before = previous : next : earlier, after = later}
  (previous : second : earlier, []) -> editor {before = second : previous : earlier}
  _ -> editor

yank :: Text -> Editor -> Editor
yank text editor = editor {before = reverse (Text.unpack text) <> editor.before}

removed :: Editor -> Editor -> Text
removed old new
  | length new.before < length old.before =
      Text.pack (reverse (take (length old.before - length new.before) old.before))
  | otherwise = Text.pack (take (length old.after - length new.after) old.after)
