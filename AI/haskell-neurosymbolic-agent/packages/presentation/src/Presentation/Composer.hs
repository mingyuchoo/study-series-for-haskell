module Presentation.Composer
  ( Composer (..)
  , initial
  , edit
  , put
  , cut
  , sent
  , loaded
  , recalled
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Editor (Editor)
import Presentation.Editor qualified as Editor

data Composer = Composer
  { editor :: Editor
  , history :: [Text]
  , recall :: Maybe Int
  , killed :: Text
  }
  deriving stock (Eq, Show)

initial :: Composer
initial = Composer {editor = Editor.empty, history = [], recall = Nothing, killed = Text.empty}

edit :: (Editor -> Editor) -> Composer -> Composer
edit apply composer = composer {editor = apply composer.editor, recall = Nothing}

put :: Editor -> Composer -> Composer
put editor composer = composer {editor}

cut :: (Editor -> Editor) -> Composer -> Composer
cut apply composer
  | Text.null removed = changed
  | otherwise = changed {killed = removed}
  where
    changed = edit apply composer
    removed = Editor.removed composer.editor changed.editor

remember :: [Text] -> Text -> [Text]
remember history text = case history of
  latest : _ | latest == text -> history
  _
    | Text.null (Text.strip text) -> history
    | otherwise -> text : history

sent :: Composer -> Composer
sent composer =
  composer
    { editor = Editor.empty
    , recall = Nothing
    , history = remember composer.history (Editor.contents composer.editor)
    }

loaded :: [Text] -> Composer -> Composer
loaded history composer = composer {history, recall = Nothing}

recalled :: Int -> Composer -> Composer
recalled step composer = case target of
  Just index
    | Just text <- lookup index (zip [0 ..] composer.history) ->
        composer {recall = Just index, editor = Editor.ofText text}
  _ -> composer {recall = Nothing, editor = Editor.empty}
  where
    target = case composer.recall of
      Nothing
        | step > 0 -> Just 0
        | otherwise -> Nothing
      Just index
        | index + step < 0 -> Nothing
        | otherwise -> Just (min (index + step) (length composer.history - 1))
