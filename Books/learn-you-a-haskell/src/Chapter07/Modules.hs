module Chapter07.Modules
  where

import Data.Char (chr, digitToInt, isDigit, ord)
import Data.List
  ( any
  , find
  , foldl'
  , group
  , isInfixOf
  , isPrefixOf
  , length
  , nub
  , sort
  , tails
  , words
  )
import Data.Map qualified as Map (Map, fromList, fromListWith, insert, lookup, map, size)

numUniques :: (Eq a) => [a] -> Int
numUniques = length . nub

wordNums :: String -> [(String, Int)]
wordNums = map (\w -> (head w, length w)) . group . sort . words

isIn :: (Eq a) => [a] -> [a] -> Bool
isIn needle haystack = any (needle `isPrefixOf`) (tails haystack)

encode :: Int -> String -> String
encode offset = map (chr . (+ offset) . ord)

decode :: Int -> String -> String
decode shift = encode (negate shift)

firstTo :: Int -> Maybe Int
firstTo n = find (\x -> digitSum x == n) [1 ..]
  where
    digitSum :: Int -> Int
    digitSum = sum . map digitToInt . show

findPhoneNumber :: (Eq k) => k -> [(k, v)] -> Maybe v
findPhoneNumber key =
  foldr (\(k, v) acc -> if key == k then Just v else acc) Nothing

phoneBook :: [(String, String)]
phoneBook =
  [ ("betty", "555-2938")
  , ("betty", "342-2492")
  , ("bonnie", "452-2928")
  , ("patsy", "493-2928")
  , ("patsy", "827-2928")
  , ("lucille", "205-2928")
  , ("wendy", "939-8282")
  , ("penny", "853-2492")
  , ("penny", "555-1122")
  , ("penny", "342-0234")
  ]

string2digits :: String -> [Int]
string2digits = map digitToInt . filter isDigit

phoneBook' :: Map.Map String String
phoneBook' = Map.fromList phoneBook

phoneBookToMap :: (Ord k) => [(k, String)] -> Map.Map k String
phoneBookToMap =
  Map.fromListWith add
  where
    add number1 number2 = number1 ++ ", " ++ number2

phoneBookToMap' :: (Ord k) => [(k, a)] -> Map.Map k [a]
phoneBookToMap' xs = Map.fromListWith (++) $ map (\(k, v) -> (k, [v])) xs

someFunc :: IO ()
someFunc = do
  print $ numUniques [1, 2, 3, 4, 5]
  print $ wordNums "foo bar foo baz"
  print $ "art" `isIn` "party"
  print $ "art" `isInfixOf` "party"
  print $ decode 3 $ encode 3 "Hey, Mark"
  print $ firstTo 40
  print $ findPhoneNumber "penny" phoneBook
