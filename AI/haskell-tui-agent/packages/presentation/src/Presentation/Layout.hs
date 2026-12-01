module Presentation.Layout
  ( Map (..)
  , Layout
  , sequential
  , empty
  , ofEntries
  , width
  , total
  , entries
  , newest
  , push
  , extendAssistant
  , replaceTool
  , resize
  , window
  ) where

import Data.Text (Text)
import Presentation.Transcript (Entry, Line)
import Presentation.Transcript qualified as Transcript

newtype Map = Map (forall a b. (a -> b) -> [a] -> [b])

data Block = Block
  { entry :: Entry
  , revLines :: [Line]
  , height :: Int
  }
  deriving stock (Eq, Show)

data Layout = Layout
  { width :: Int
  , blocks :: [Block]
  , total :: Int
  }
  deriving stock (Eq, Show)

sequential :: Map
sequential = Map map

block :: Int -> Entry -> Block
block columns entry = Block {entry, revLines = reverse rows, height = length rows}
  where
    rows = Transcript.entryLines columns entry

empty :: Int -> Layout
empty columns = Layout {width = columns, blocks = [], total = 0}

ofEntries :: Map -> Int -> [Entry] -> Layout
ofEntries (Map apply) columns items =
  Layout {width = columns, blocks, total = sum (map (.height) blocks)}
  where
    blocks = apply (block columns) items

width :: Layout -> Int
width layout = layout.width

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
    added = block layout.width entry

extendAssistant :: Layout -> Text -> Maybe Layout
extendAssistant layout delta = case layout.blocks of
  Block {entry = Transcript.Assistant text, revLines = final : earlier, height} : older ->
    Just
      layout
        { blocks = extended : older
        , total = layout.total - 1 + added
        }
    where
      tail_ = Transcript.continueAssistant layout.width final delta
      added = length tail_
      extended =
        Block
          { entry = Transcript.Assistant (text <> delta)
          , revLines = reverse tail_ <> earlier
          , height = height - 1 + added
          }
  _ -> Nothing

replaceTool :: Layout -> Text -> Text -> Maybe Layout
replaceTool layout toolId line = search [] layout.blocks
  where
    search seen = \case
      [] -> Nothing
      Block {entry = Transcript.Tool {id = current}, height} : older
        | current == toolId ->
            let replaced = block layout.width Transcript.Tool {id = toolId, line}
             in Just
                  layout
                    { blocks = reverse seen <> (replaced : older)
                    , total = layout.total - height + replaced.height
                    }
      candidate : older -> search (candidate : seen) older

resize :: Map -> Layout -> Int -> Layout
resize strategy layout columns
  | columns == layout.width = layout
  | otherwise = ofEntries strategy columns (entries layout)

window :: Layout -> Int -> Int -> [Line]
window layout rows scroll = take rows (drop (length gathered - wanted) gathered)
  where
    wanted = rows + scroll
    gathered = collect [] 0 layout.blocks
    collect rowsSoFar seen = \case
      [] -> rowsSoFar
      _ | seen >= wanted -> rowsSoFar
      current : older -> collect (reverse current.revLines <> rowsSoFar) (seen + current.height) older
