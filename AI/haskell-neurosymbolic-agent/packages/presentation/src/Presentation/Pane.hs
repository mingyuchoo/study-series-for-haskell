module Presentation.Pane
  ( Status (..)
  , Origin (..)
  , Run (..)
  , Pane (..)
  , Split (..)
  , Visibility (..)
  , Opening (..)
  , start
  , begin
  , reveal
  , hide
  , append
  , finish
  , feed
  , record
  , current
  , printed
  , toggle
  , scroll
  , extent
  , bounded
  , clean
  , heading
  , headingLine
  , title
  , window
  , report
  , split
  , beside
  , beneath
  , covers
  , maxRows
  , maxRuns
  , minSideColumns
  ) where

import Data.Char (isAlpha)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Attributes (Attr)
import Graphics.Vty.Attributes qualified as Attributes
import Presentation.Ansi qualified as Ansi
import Presentation.ShellSyntax qualified as ShellSyntax
import Presentation.Transcript (Segment (Segment))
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
  , rows :: [[Segment]]
  , partial :: Text
  , paint :: Ansi.Paint
  , mark :: ShellSyntax.Mark
  , status :: Status
  }
  deriving stock (Eq, Show)

data Pane = Pane
  { runs :: [Run]
  , offset :: Int
  , visibility :: Visibility
  }
  deriving stock (Eq, Show)

data Visibility
  = Hidden
  | Shown
  deriving stock (Eq, Show)

data Opening
  = Manual
  | Automatic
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

fresh :: Origin -> Text -> Run
fresh origin command =
  Run
    { origin
    , command
    , rows = []
    , partial = Text.empty
    , paint = Ansi.plain
    , mark = ShellSyntax.Ordinary
    , status = Running
    }

begin :: Origin -> Text -> Maybe Pane -> Pane
begin origin command earlier =
  Pane
    { runs = take maxRuns (fresh origin command : maybe [] (.runs) earlier)
    , offset = 0
    , visibility = maybe Hidden (.visibility) earlier
    }

reveal :: Pane -> Pane
reveal pane = pane {visibility = Shown}

hide :: Pane -> Pane
hide pane = pane {visibility = Hidden}

start :: Text -> Maybe Pane -> Pane
start command = reveal . begin User command

current :: Pane -> Maybe Run
current pane = listToMaybe pane.runs

printed :: Run -> [Text]
printed run = map Ansi.text run.rows

clean :: Text -> Text
clean = Ansi.text . snd . Ansi.line Ansi.plain

uncoloured :: [Segment] -> Bool
uncoloured = all (\segment -> segment.attr == Attributes.defAttr)

coloured :: Run -> Text -> (Ansi.Paint, ShellSyntax.Mark, [Segment])
coloured run written
  | run.paint == Ansi.plain && after == Ansi.plain && uncoloured segments =
      (after, mark, ShellSyntax.output mark (Ansi.text segments))
  | otherwise = (after, run.mark, segments)
  where
    (after, segments) = Ansi.line run.paint written
    mark
      | ShellSyntax.hunk (Ansi.text segments) = ShellSyntax.Changes
      | otherwise = run.mark

stored :: [Text] -> Run -> Run
stored added run = foldl keep run added
  where
    keep kept written =
      let (paint, mark, segments) = coloured kept written
       in kept {rows = take maxRows (segments : kept.rows), paint, mark}

onCurrent :: (Run -> Run) -> Pane -> Pane
onCurrent change pane = case pane.runs of
  run : earlier -> pane {runs = change run : earlier}
  [] -> pane

held :: Int -> Pane -> Pane
held added pane
  | pane.offset > 0 = pane {offset = pane.offset + added}
  | otherwise = pane

append :: Text -> Pane -> Pane
append written = held 1 . onCurrent (stored [written])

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
      Just written -> (stored written (fresh run.origin run.command)) {status}
      Nothing -> (settled run) {status}

toggle :: Pane -> Pane
toggle pane = case pane.visibility of
  Shown -> hide pane
  Hidden -> reveal pane

state :: Status -> Text
state = \case
  Running -> "running"
  Exited code -> "exit " <> Text.pack (show code)
  Stopped reason -> reason
  Done -> "done"
  Failed -> "failed"

foreground :: Attributes.Color -> Attr
foreground = Attributes.withForeColor Attributes.defAttr

stateAttr :: Status -> Attr
stateAttr = \case
  Running -> foreground Attributes.yellow
  Exited 0 -> foreground Attributes.green
  Exited _ -> foreground Attributes.red
  Stopped _ -> foreground Attributes.yellow
  Done -> foreground Attributes.green
  Failed -> foreground Attributes.red

sign :: Origin -> Segment
sign = \case
  User -> Segment (foreground Attributes.brightCyan `Attributes.withStyle` Attributes.bold) "! "
  Agent _ -> Segment (foreground Attributes.brightMagenta) "● "

brief :: Text -> Text
brief = Text.unwords . Text.words

headingLine :: Run -> [Segment]
headingLine run =
  sign run.origin
    : ShellSyntax.command (brief run.command)
      <> [ Segment (foreground Attributes.brightBlack) " · "
         , Segment (stateAttr run.status) (state run.status)
         ]

heading :: Run -> Text
heading = Ansi.text . headingLine

listing :: Pane -> [[Segment]]
listing pane = drop 1 (concatMap entry pane.runs)
  where
    entry run = [] : pending run <> run.rows <> [headingLine run]
    pending run = [snd (Ansi.line run.paint run.partial) | not (Text.null run.partial)]

extent :: Pane -> Int
extent pane = length (listing pane)

bounded :: Int -> Pane -> Pane
bounded rows pane = pane {offset = max 0 (min (extent pane - rows) pane.offset)}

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
      | pane.offset > 0 = " · " <> Text.pack (show pane.offset) <> " lines up (End: newest)"
      | otherwise = ""

window :: Int -> Int -> Pane -> [[Segment]]
window width height pane = drop (length wrapped - height) wrapped
  where
    visible = take height (drop pane.offset (listing pane))
    wrapped = concatMap (map (.segments) . Transcript.wrapSegments (max 1 width)) (reverse visible)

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
                  : reverse (take reportedRows (filter worded (printed run)))
              )
          )
  _ -> Nothing
  where
    worded = Text.any isAlpha

split :: (Int, Int) -> Maybe Pane -> Split
split (columns, rows) = \case
  Just pane
    | pane.visibility == Shown && columns >= minSideColumns -> Side (columns * 2 `div` 5)
    | pane.visibility == Shown -> Below (max 3 ((rows - 3) `div` 3))
  _ -> Whole

beside :: Int -> Int -> Int
beside width columns = max 10 (width - columns - 1)

beneath :: Int -> Int -> Int
beneath height rows = max 2 (min rows (height - 1))

covers :: Int -> Int -> Split -> (Int, Int) -> Bool
covers width height place (column, row) = case place of
  Whole -> False
  Side columns -> inside && column > beside width columns
  Below rows -> inside && row > height - beneath height rows
  where
    inside = row >= 1 && row <= height
