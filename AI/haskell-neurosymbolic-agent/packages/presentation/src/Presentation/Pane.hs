module Presentation.Pane
  ( Status (..)
  , Pane (..)
  , Split (..)
  , start
  , append
  , finish
  , toggle
  , scroll
  , clean
  , title
  , window
  , report
  , split
  , maxRows
  , minSideColumns
  ) where

import Data.Char (isAlpha)
import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Transcript qualified as Transcript

data Status
  = Running
  | Exited Int
  | Stopped Text
  deriving stock (Eq, Show)

data Pane = Pane
  { command :: Text
  , rows :: [Text]
  , status :: Status
  , offset :: Int
  , shown :: Bool
  }
  deriving stock (Eq, Show)

data Split
  = Whole
  | Side Int
  | Below Int
  deriving stock (Eq, Show)

maxRows :: Int
maxRows = 2000

minSideColumns :: Int
minSideColumns = 100

reportedRows :: Int
reportedRows = 20

start :: Text -> Pane
start command = Pane {command, rows = [], status = Running, offset = 0, shown = True}

escape :: Char
escape = '\ESC'

bell :: Char
bell = '\BEL'

afterSequence :: Text -> Text
afterSequence text = case Text.uncons text of
  Just ('[', rest) -> Text.drop 1 (Text.dropWhile (not . final) rest)
  Just (']', rest) -> afterString rest
  Just (_, rest) -> rest
  Nothing -> Text.empty
  where
    final character = character >= '@' && character <= '~'

afterString :: Text -> Text
afterString text = case Text.uncons ended of
  Just (character, rest)
    | character == bell -> rest
    | otherwise -> Text.drop 1 rest
  Nothing -> Text.empty
  where
    ended = Text.dropWhile (\character -> character /= bell && character /= escape) text

withoutSequences :: Text -> Text
withoutSequences text = case Text.break (== escape) text of
  (plain, rest)
    | Text.null rest -> plain
    | otherwise -> plain <> withoutSequences (afterSequence (Text.drop 1 rest))

clean :: Text -> Text
clean line = withoutSequences (snd (Text.breakOnEnd "\r" (Text.dropWhileEnd (== '\r') line)))

append :: Text -> Pane -> Pane
append line pane =
  pane
    { rows = take maxRows (clean line : pane.rows)
    , offset = if pane.offset > 0 then min maxRows (pane.offset + 1) else 0
    }

finish :: Status -> Pane -> Pane
finish status pane = pane {status}

toggle :: Pane -> Pane
toggle pane = pane {shown = not pane.shown}

scroll :: Int -> Pane -> Pane
scroll step pane = pane {offset = max 0 (min (length pane.rows) (pane.offset + step))}

state :: Status -> Text
state = \case
  Running -> "running"
  Exited code -> "exit " <> Text.pack (show code)
  Stopped reason -> reason

title :: Pane -> Text
title pane = " ! " <> pane.command <> " · " <> state pane.status <> scrolled
  where
    scrolled
      | pane.offset > 0 = " · " <> Text.pack (show pane.offset) <> " lines up (Ctrl-F: down)"
      | otherwise = ""

window :: Int -> Int -> Pane -> [Text]
window width height pane = drop (length wrapped - height) wrapped
  where
    visible = take height (drop pane.offset pane.rows)
    wrapped = concatMap (Transcript.wrapPlain (max 1 width)) (reverse visible)

report :: Pane -> Maybe Text
report pane = case pane.status of
  Exited code
    | code /= 0 ->
        Just
          ( Text.intercalate
              "\n"
              ( ( "The user ran `"
                    <> pane.command
                    <> "` in the working directory and it failed with exit status "
                    <> Text.pack (show code)
                    <> ". The end of its output:"
                )
                  : reverse (take reportedRows (filter worded pane.rows))
              )
          )
  _ -> Nothing
  where
    worded = Text.any isAlpha

split :: (Int, Int) -> Maybe Pane -> Split
split (columns, rows) = \case
  Just pane
    | pane.shown && columns >= minSideColumns -> Side (columns * 2 `div` 5)
    | pane.shown -> Below (max 3 ((rows - 3) `div` 3))
  _ -> Whole
