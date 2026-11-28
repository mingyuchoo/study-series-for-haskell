module Hfm.Domain.Fuzzy
    ( filterItems
    , fuzzyMatchScore
    ) where

import           Data.List   (sortOn)
import qualified Data.Text   as T
import qualified Data.Vector as Vec



fuzzyMatchScore :: T.Text -> T.Text -> Maybe Int
fuzzyMatchScore query text = go (T.toLower query) (T.toLower text) 0
  where
    go q t gaps = case (T.uncons q, T.uncons t) of
      (Nothing, _) -> Just gaps
      (_, Nothing) -> Nothing
      (Just (qc, qr), Just (tc, tr))
        | qc == tc -> go qr tr gaps
        | otherwise -> go q tr (gaps + 1)

pathDepth :: T.Text -> Int
pathDepth t = T.count "/" t + T.count "\\" t

filterItems :: T.Text -> Vec.Vector T.Text -> Vec.Vector T.Text
filterItems query items
  | T.null query = items
  | otherwise = Vec.fromList . map snd . sortOn fst $ scored
  where
    scored =
      [ ((score, pathDepth item), item)
      | item <- Vec.toList items
      , Just score <- [fuzzyMatchScore query item]
      ]
