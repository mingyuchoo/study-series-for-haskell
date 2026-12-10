module Presentation.Table
  ( render
  , fitWidths
  ) where

import Data.List (intercalate, sort, transpose)
import Data.Text (Text)
import Data.Text qualified as Text
import Presentation.Highlight
  ( Alignment (..)
  , Span (..)
  , Style (..)
  , Table (..)
  , TableRow (..)
  , combine
  , merge
  )
import Presentation.Wrap qualified as Wrap

spansWidth :: [Span] -> Int
spansWidth = sum . map (Wrap.textWidth . (.text))

padTo :: Int -> a -> [a] -> [a]
padTo count fallback items = take count (items <> repeat fallback)

columnCount :: Table -> Int
columnCount table = maximum (1 : map rowWidth table.rows)
  where
    rowWidth = \case
      HeaderRow cells -> length cells
      BodyRow cells -> length cells
      DividerRow -> 0

normalizeRows :: Int -> [TableRow] -> [TableRow]
normalizeRows cols = map normalize
  where
    normalize = \case
      HeaderRow cells -> HeaderRow (padTo cols [] cells)
      BodyRow cells -> BodyRow (padTo cols [] cells)
      DividerRow -> DividerRow

naturalWidths :: Int -> [TableRow] -> [Int]
naturalWidths cols = foldl combineRow (replicate cols 1)
  where
    combineRow widths = \case
      HeaderRow cells -> zipWith max widths (map spansWidth cells)
      BodyRow cells -> zipWith max widths (map spansWidth cells)
      DividerRow -> widths

waterCap :: Int -> [Int] -> (Int, Int)
waterCap budget sorted = go budget (length sorted) sorted
  where
    go remaining remainingCount = \case
      [] -> (1, 0)
      width : rest
        | width * remainingCount <= remaining ->
            go (remaining - width) (remainingCount - 1) rest
        | remaining <= remainingCount -> (1, 0)
        | otherwise ->
            (remaining `div` remainingCount, remaining `mod` remainingCount)

fitWidths :: Int -> [Int] -> [Int]
fitWidths budget widths
  | sum widths <= budget = widths
  | otherwise = snd (foldl apply (extra, []) widths)
  where
    (cap, extra) = waterCap budget (sort widths)
    apply (bonus, acc) width
      | width <= cap = (bonus, acc <> [width])
      | bonus > 0 = (bonus - 1, acc <> [cap + 1])
      | otherwise = (0, acc <> [cap])

border :: Text -> Text -> Text -> [Int] -> [Span]
border left mid right widths =
  [ Span
      TableBorder
      (left <> Text.intercalate mid [Text.replicate (width + 2) "─" | width <- widths] <> right)
  ]

spaces :: Int -> [Span]
spaces count
  | count <= 0 = []
  | otherwise = [Span Plain (Text.replicate count " ")]

alignCell :: Int -> Alignment -> [Span] -> [Span]
alignCell width alignment cell = case alignment of
  AlignLeft -> cell <> spaces padding
  AlignRight -> spaces padding <> cell
  AlignCenter ->
    let leftPad = padding `div` 2
     in spaces leftPad <> cell <> spaces (padding - leftPad)
  where
    padding = max 0 (width - spansWidth cell)

styleHeader :: [Span] -> [Span]
styleHeader = map (\item -> item {style = combine TableHeader item.style})

renderCells :: [Int] -> [Alignment] -> [[Span]] -> [[Span]]
renderCells widths alignments cells = map renderRow transposed
  where
    wrapped = zipWith Wrap.wrapSpans widths cells
    height = maximum (1 : map length wrapped)
    padded = map (padTo height []) wrapped
    transposed = transpose padded
    renderRow lineCells =
      merge $
        [Span TableBorder "│ "]
          <> intercalate
            [Span TableBorder " │ "]
            (zipWith3 alignCell widths alignments lineCells)
          <> [Span TableBorder " │"]

renderBordered :: [Int] -> [Alignment] -> [TableRow] -> [[Span]]
renderBordered widths alignments rows =
  [border "┌" "┬" "┐" widths]
    <> concatMap renderRow rows
    <> [border "└" "┴" "┘" widths]
  where
    renderRow = \case
      HeaderRow cells -> renderCells widths alignments (map styleHeader cells)
      BodyRow cells -> renderCells widths alignments cells
      DividerRow -> [border "├" "┼" "┤" widths]

renderCompact :: Int -> [TableRow] -> [[Span]]
renderCompact width = concatMap renderRow
  where
    renderRow = \case
      HeaderRow cells ->
        Wrap.wrapSpans
          width
          (merge (intercalate [Span TableBorder " · "] (map styleHeader cells)))
      BodyRow cells ->
        Wrap.wrapSpans width (merge (intercalate [Span TableBorder " · "] cells))
      DividerRow ->
        [[Span TableBorder (Text.replicate (max 1 width) "─")]]

render :: Int -> Table -> [[Span]]
render width table
  | width < 4 * cols + 1 = renderCompact width normalized
  | otherwise = renderBordered fitted alignments normalized
  where
    cols = columnCount table
    alignments = padTo cols AlignLeft table.alignments
    normalized = normalizeRows cols table.rows
    budget = width - (3 * cols + 1)
    fitted = fitWidths budget (naturalWidths cols normalized)
