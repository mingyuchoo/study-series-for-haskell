module Presentation.Pane
  ( Status (..)
  , Origin (..)
  , Run (..)
  , Row (..)
  , Pane (..)
  , Split (..)
  , start
  , begin
  , append
  , finish
  , feed
  , record
  , current
  , toggle
  , scroll
  , clean
  , heading
  , title
  , window
  , report
  , split
  , maxRows
  , maxRuns
  , minSideColumns
  ) where

import Data.Char (isAlpha)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Transcript qualified as Transcript

data Status
  = Running
  | Exited Int
  | Stopped Text
  | Done
  | Failed
  deriving stock (Eq, Show)

data Origin
  = User
  | Agent Text
  deriving stock (Eq, Show)

data Run = Run
  { origin :: Origin
  , command :: Text
  , rows :: [Text]
  , partial :: Text
  , status :: Status
  }
  deriving stock (Eq, Show)

data Row
  = Heading Text
  | Output Text
  deriving stock (Eq, Show)

data Pane = Pane
  { runs :: [Run]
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

maxRuns :: Int
maxRuns = 50

minSideColumns :: Int
minSideColumns = 100

reportedRows :: Int
reportedRows = 20

begin :: Origin -> Text -> Maybe Pane -> Pane
begin origin command earlier =
  Pane
    { runs =
        take
          maxRuns
          ( Run {origin, command, rows = [], partial = Text.empty, status = Running}
              : maybe [] (.runs) earlier
          )
    , offset = 0
    , shown = maybe False (.shown) earlier
    }

start :: Text -> Maybe Pane -> Pane
start command earlier = (begin User command earlier) {shown = True}

current :: Pane -> Maybe Run
current pane = listToMaybe pane.runs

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

stored :: [Text] -> Run -> Run
stored added run = run {rows = take maxRows (reverse (map clean added) <> run.rows)}

onCurrent :: (Run -> Run) -> Pane -> Pane
onCurrent change pane = case pane.runs of
  run : earlier -> pane {runs = change run : earlier}
  [] -> pane

held :: Int -> Pane -> Pane
held added pane
  | pane.offset > 0 = pane {offset = pane.offset + added}
  | otherwise = pane

append :: Text -> Pane -> Pane
append line = held 1 . onCurrent (stored [line])

finish :: Status -> Pane -> Pane
finish status = onCurrent (\run -> (settled run) {status})

settled :: Run -> Run
settled run
  | Text.null run.partial = run
  | otherwise = (stored [run.partial] run) {partial = Text.empty}

pieced :: Text -> Run -> Run
pieced piece run = case reverse (Text.splitOn "\n" (run.partial <> piece)) of
  rest : whole -> (stored (reverse whole) run) {partial = rest}
  [] -> run

onAgent :: Text -> (Run -> Run) -> Pane -> Pane
onAgent key change pane = steady pane pane {runs = map choose pane.runs}
  where
    choose run
      | run.origin == Agent key = change run
      | otherwise = run

steady :: Pane -> Pane -> Pane
steady before after
  | before.offset > 0 =
      after {offset = max 0 (before.offset + length (listing after) - length (listing before))}
  | otherwise = after

feed :: Text -> Text -> Pane -> Pane
feed key piece = onAgent key (pieced piece)

record :: Text -> Status -> Maybe [Text] -> Pane -> Pane
record key status whole = onAgent key finished
  where
    finished run = case whole of
      Just printed -> (stored printed run {rows = [], partial = Text.empty}) {status}
      Nothing -> (settled run) {status}

toggle :: Pane -> Pane
toggle pane = pane {shown = not pane.shown}

state :: Status -> Text
state = \case
  Running -> "running"
  Exited code -> "exit " <> Text.pack (show code)
  Stopped reason -> reason
  Done -> "done"
  Failed -> "failed"

mark :: Origin -> Text
mark = \case
  User -> "! "
  Agent _ -> "● "

heading :: Run -> Text
heading run = mark run.origin <> Text.unwords (Text.words run.command) <> " · " <> state run.status

listing :: Pane -> [Row]
listing pane = drop 1 (concatMap entry pane.runs)
  where
    entry run = Output "" : map Output (pending run <> run.rows) <> [Heading (heading run)]
    pending run = [clean run.partial | not (Text.null run.partial)]

scroll :: Int -> Pane -> Pane
scroll step pane = pane {offset = max 0 (min (length (listing pane)) (pane.offset + step))}

title :: Pane -> Text
title pane = " Terminal · " <> counted <> scrolled
  where
    total = length pane.runs
    counted
      | total == 1 = "1 command"
      | otherwise = Text.pack (show total) <> " commands"
    scrolled
      | pane.offset > 0 = " · " <> Text.pack (show pane.offset) <> " lines up (Ctrl-F: down)"
      | otherwise = ""

window :: Int -> Int -> Pane -> [Row]
window width height pane = drop (length wrapped - height) wrapped
  where
    visible = take height (drop pane.offset (listing pane))
    wrapped = concatMap wrap (reverse visible)
    wrap = \case
      Heading text -> map Heading (Transcript.wrapPlain (max 1 width) text)
      Output text -> map Output (Transcript.wrapPlain (max 1 width) text)

report :: Run -> Maybe Text
report run = case (run.origin, run.status) of
  (User, Exited code)
    | code /= 0 ->
        Just
          ( Text.intercalate
              "\n"
              ( ( "The user ran `"
                    <> run.command
                    <> "` in the working directory and it failed with exit status "
                    <> Text.pack (show code)
                    <> ". The end of its output:"
                )
                  : reverse (take reportedRows (filter worded run.rows))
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
