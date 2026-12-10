module Presentation.Layout
  ( Map (..)
  , Layout
  , sequential
  , empty
  , emptyWith
  , ofEntries
  , ofEntriesWith
  , width
  , mode
  , total
  , entries
  , newest
  , push
  , extendAssistant
  , replaceTool
  , resize
  , setMode
  , window
  ) where

import Data.Text (Text)
import Presentation.Syntax qualified as Syntax
import Presentation.Transcript (Entry, Line, Tail)
import Presentation.Transcript qualified as Transcript

newtype Map = Map (forall a b. (a -> b) -> [a] -> [b])

data Block = Block
  { entry :: Entry
  , revLines :: [Line]
  , height :: Int
  , tail :: Maybe Tail
  }
  deriving stock (Eq, Show)

data Layout = Layout
  { width :: Int
  , mode :: Syntax.Mode
  , blocks :: [Block]
  , total :: Int
  }
  deriving stock (Eq, Show)

sequential :: Map
sequential = Map map

block :: Syntax.Mode -> Int -> Entry -> Block
block currentMode columns entry =
  Block {entry, revLines = reverse rows, height = length rows, tail = tail_}
  where
    (rows, tail_) = Transcript.entryLayoutWith currentMode columns entry

emptyWith :: Syntax.Mode -> Int -> Layout
emptyWith currentMode columns =
  Layout {width = columns, mode = currentMode, blocks = [], total = 0}

empty :: Int -> Layout
empty = emptyWith Syntax.Rendered

ofEntriesWith :: Map -> Syntax.Mode -> Int -> [Entry] -> Layout
ofEntriesWith (Map apply) currentMode columns items =
  Layout {width = columns, mode = currentMode, blocks, total = sum (map (.height) blocks)}
  where
    blocks = apply (block currentMode columns) items

ofEntries :: Map -> Int -> [Entry] -> Layout
ofEntries strategy = ofEntriesWith strategy Syntax.Rendered

width :: Layout -> Int
width layout = layout.width

mode :: Layout -> Syntax.Mode
mode layout = layout.mode

total :: Layout -> Int
total layout = layout.total

entries :: Layout -> [Entry]
entries layout = map (.entry) layout.blocks

newest :: Layout -> Maybe Entry
newest layout = case layout.blocks of
  latest : _ -> Just latest.entry
  [] -> Nothing

push :: Layout -> Entry -> Layout
push layout entry =
  layout {blocks = added : layout.blocks, total = layout.total + added.height}
  where
    added = block layout.mode layout.width entry

extendAssistant :: Layout -> Text -> Maybe Layout
extendAssistant layout delta = case layout.blocks of
  Block
    { entry = Transcript.Assistant speaker format text
    , revLines
    , height
    , tail = Just previous
    }
    : older ->
      Just
        layout
          { blocks = extended : older
          , total = layout.total - replaced + added
          }
      where
        (replaced, rows, next) = Transcript.continueAssistant layout.width previous delta
        added = length rows
        extended =
          Block
            { entry = Transcript.Assistant speaker format (text <> delta)
            , revLines = reverse rows <> drop replaced revLines
            , height = height - replaced + added
            , tail = Just next
            }
  _ -> Nothing

replaceTool :: Layout -> Text -> Text -> Maybe Layout
replaceTool layout toolId line = search [] layout.blocks
  where
    search seen = \case
      [] -> Nothing
      Block {entry = Transcript.Tool {id = current}, height} : older
        | current == toolId ->
            let replaced = block layout.mode layout.width Transcript.Tool {id = toolId, line}
             in Just
                  layout
                    { blocks = reverse seen <> (replaced : older)
                    , total = layout.total - height + replaced.height
                    }
      candidate : older -> search (candidate : seen) older

resize :: Map -> Layout -> Int -> Layout
resize strategy layout columns
  | columns == layout.width = layout
  | otherwise = ofEntriesWith strategy layout.mode columns (entries layout)

setMode :: Map -> Layout -> Syntax.Mode -> Layout
setMode strategy layout next
  | next == layout.mode = layout
  | otherwise = ofEntriesWith strategy next layout.width (entries layout)

window :: Layout -> Int -> Int -> [Line]
window layout rows scroll = take rows (drop (length gathered - wanted) gathered)
  where
    wanted = rows + scroll
    gathered = collect [] 0 layout.blocks
    collect rowsSoFar seen = \case
      [] -> rowsSoFar
      _ | seen >= wanted -> rowsSoFar
      current : older -> collect (reverse current.revLines <> rowsSoFar) (seen + current.height) older
