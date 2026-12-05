module Hfm.Domain.Selection
  ( Selection
  , selectAt
  , selectStep
  , selectedElement
  , selection
  , selectionIndex
  , selectionItems
  ) where

import Data.Maybe (fromMaybe)
import Data.Vector qualified as Vec

data Selection a = Selection (Vec.Vector a) (Maybe Int)
  deriving (Eq, Show)

selection :: [a] -> Selection a
selection xs
  | null xs = Selection Vec.empty Nothing
  | otherwise = Selection (Vec.fromList xs) (Just 0)

selectionItems :: Selection a -> Vec.Vector a
selectionItems (Selection xs _) = xs

selectionIndex :: Selection a -> Maybe Int
selectionIndex (Selection _ index) = index

selectedElement :: Selection a -> Maybe (Int, a)
selectedElement (Selection xs index) = do
  i <- index
  value <- xs Vec.!? i
  pure (i, value)

selectAt :: Int -> Selection a -> Selection a
selectAt index (Selection xs _)
  | count == 0 = Selection xs Nothing
  | otherwise = Selection xs (Just (max 0 (min (count - 1) requested)))
  where
    count = Vec.length xs
    requested
      | index < 0 = count + index
      | otherwise = index

selectStep :: Int -> Selection a -> Selection a
selectStep step selected = selectAt (max 0 (fromMaybe 0 (selectionIndex selected) + step)) selected
