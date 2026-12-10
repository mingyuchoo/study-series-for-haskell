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
  , toggleFoldAt
  , codeBlockAt
  , window
  ) where

import Data.IntSet (IntSet)
import Data.IntSet qualified as IntSet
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
  , folded :: IntSet
  , collapsed :: Bool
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

buildBlock :: Syntax.Mode -> Int -> IntSet -> Bool -> Entry -> Block
buildBlock currentMode columns folded collapsed entry =
  Block
    { entry
    , revLines = reverse displayed
    , height = length displayed
    , tail = tail_
    , folded
    , collapsed
    }
  where
    (rawRows, tail_) = Transcript.entryLayoutWith currentMode columns entry
    displayed = case entry of
      Transcript.Assistant speaker _ _
        | collapsed ->
            let headerRows = maybe 0 (const 2) speaker
                bodyCount = max 0 (length rawRows - headerRows)
             in Transcript.collapsedAssistant columns speaker bodyCount
      Transcript.Assistant {}
        | not (IntSet.null folded) ->
            Transcript.applyCodeFolds columns folded rawRows
      _ -> rawRows

block :: Syntax.Mode -> Int -> Entry -> Block
block currentMode columns = buildBlock currentMode columns IntSet.empty False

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
    , folded
    , collapsed
    }
    : older
      | not collapsed && IntSet.null folded ->
          let (replaced, rows, next) = Transcript.continueAssistant layout.width previous delta
              added = length rows
              extended =
                Block
                  { entry = Transcript.Assistant speaker format (text <> delta)
                  , revLines = reverse rows <> drop replaced revLines
                  , height = height - replaced + added
                  , tail = Just next
                  , folded
                  , collapsed
                  }
           in Just
                layout
                  { blocks = extended : older
                  , total = layout.total - replaced + added
                  }
      | otherwise ->
          let rebuilt =
                buildBlock
                  layout.mode
                  layout.width
                  folded
                  collapsed
                  (Transcript.Assistant speaker format (text <> delta))
           in Just
                layout
                  { blocks = rebuilt : older
                  , total = layout.total - height + rebuilt.height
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

rebuildAll :: Map -> Syntax.Mode -> Int -> [Block] -> Layout
rebuildAll (Map apply) nextMode columns currentBlocks =
  Layout
    { width = columns
    , mode = nextMode
    , blocks = rebuilt
    , total = sum (map (.height) rebuilt)
    }
  where
    rebuilt =
      apply
        (\item -> buildBlock nextMode columns item.folded item.collapsed item.entry)
        currentBlocks

resize :: Map -> Layout -> Int -> Layout
resize strategy layout columns
  | columns == layout.width = layout
  | otherwise = rebuildAll strategy layout.mode columns layout.blocks

setMode :: Map -> Layout -> Syntax.Mode -> Layout
setMode strategy layout next
  | next == layout.mode = layout
  | otherwise = rebuildAll strategy next layout.width layout.blocks

locateBlock :: Int -> [Block] -> Maybe ([Block], Block, [Block], Int, Int)
locateBlock targetOffset = go [] 0
  where
    go _ _ [] = Nothing
    go seen below (current : older)
      | targetOffset < below + current.height =
          let localFromBottom = targetOffset - below
              localFromTop = current.height - 1 - localFromBottom
           in Just (reverse seen, current, older, below, localFromTop)
      | otherwise = go (current : seen) (below + current.height) older

toggleInt :: Int -> IntSet -> IntSet
toggleInt key set
  | IntSet.member key set = IntSet.delete key set
  | otherwise = IntSet.insert key set

toggleFoldAt :: Layout -> Int -> Maybe (Layout, Int)
toggleFoldAt layout cursorOffset = do
  (newer, target, older, below, localFromTop) <- locateBlock cursorOffset layout.blocks
  case target.entry of
    Transcript.Assistant speaker _ _ -> do
      let forward = reverse target.revLines
          headerTop = maybe 0 (const 1) speaker
          (nextFolded, nextCollapsed, focusTopIdx) = case (target.collapsed, Transcript.codeBlockAround localFromTop forward) of
            (True, _) -> (target.folded, False, headerTop)
            (False, Just (codeIdx, openTopIdx, _)) ->
              (toggleInt codeIdx target.folded, False, openTopIdx)
            (False, Nothing) -> (target.folded, True, 1)
          rebuilt =
            buildBlock layout.mode layout.width nextFolded nextCollapsed target.entry
          clampedTop = min (max 0 (rebuilt.height - 1)) focusTopIdx
          nextCursor = below + max 0 (rebuilt.height - 1 - clampedTop)
          updated =
            layout
              { blocks = newer <> (rebuilt : older)
              , total = layout.total - target.height + rebuilt.height
              }
      pure (updated, nextCursor)
    _ -> Nothing

codeBlockAt :: Layout -> Int -> Maybe Text
codeBlockAt layout cursorOffset = do
  (_, target, _, _, localFromTop) <- locateBlock cursorOffset layout.blocks
  let forward = reverse target.revLines
  case Transcript.codeBlockAround localFromTop forward of
    Just (_, _, codeText) -> Just codeText
    Nothing -> case target.entry of
      Transcript.Assistant _ _ rawText | target.collapsed -> Just rawText
      _ -> Nothing

window :: Layout -> Int -> Int -> [Line]
window layout rows scroll = take rows (drop (length gathered - wanted) gathered)
  where
    wanted = rows + scroll
    gathered = collect [] 0 layout.blocks
    collect rowsSoFar seen = \case
      [] -> rowsSoFar
      _ | seen >= wanted -> rowsSoFar
      current : older -> collect (reverse current.revLines <> rowsSoFar) (seen + current.height) older
