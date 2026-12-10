module Presentation.Editor
  ( Editor
  , empty
  , ofText
  , contents
  , isEmpty
  , beforeCursor
  , insert
  , insertText
  , backspace
  , delete
  , left
  , right
  , wordLeft
  , wordRight
  , home
  , end
  , transpose
  , killToStart
  , killToEnd
  , killWord
  , killWordForward
  , cutToStart
  , cutToEnd
  , cutWord
  , cutWordForward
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

insertText :: Editor -> Text -> Editor
insertText = Text.foldl' insert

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

wordLeft :: Editor -> Editor
wordLeft editor = Editor {before = remaining, after = reverse moved <> editor.after}
  where
    (gaps, afterGaps) = break isAlphaNum editor.before
    (word, remaining) = span isAlphaNum afterGaps
    moved = gaps <> word

wordRight :: Editor -> Editor
wordRight editor = Editor {before = reverse moved <> editor.before, after = remaining}
  where
    (gaps, afterGaps) = break isAlphaNum editor.after
    (word, remaining) = span isAlphaNum afterGaps
    moved = gaps <> word

home :: Editor -> Editor
home editor = Editor {before = [], after = reverse editor.before <> editor.after}

end :: Editor -> Editor
end editor = Editor {before = reverse editor.after <> editor.before, after = []}

transpose :: Editor -> Editor
transpose editor = case (editor.before, editor.after) of
  (second : first : rest, []) ->
    Editor {before = first : second : rest, after = []}
  (first : restBefore, second : restAfter) ->
    Editor {before = first : second : restBefore, after = restAfter}
  _ -> editor

cutToStart :: Editor -> (Text, Editor)
cutToStart editor = (Text.pack (reverse editor.before), editor {before = []})

cutToEnd :: Editor -> (Text, Editor)
cutToEnd editor = (Text.pack editor.after, editor {after = []})

cutWord :: Editor -> (Text, Editor)
cutWord editor = (Text.pack (reverse (spaces <> word)), editor {before = remaining})
  where
    (spaces, afterSpaces) = span (== ' ') editor.before
    (word, remaining) = span (/= ' ') afterSpaces

cutWordForward :: Editor -> (Text, Editor)
cutWordForward editor = (Text.pack (gaps <> word), editor {after = remaining})
  where
    (gaps, afterGaps) = break isAlphaNum editor.after
    (word, remaining) = span isAlphaNum afterGaps

killToStart :: Editor -> Editor
killToStart = snd . cutToStart

killToEnd :: Editor -> Editor
killToEnd = snd . cutToEnd

killWord :: Editor -> Editor
killWord = snd . cutWord

killWordForward :: Editor -> Editor
killWordForward = snd . cutWordForward
