{-# LANGUAGE BangPatterns #-}

module HaskellGPT.Vocab
  ( Vocab (..)
  , decode
  , defaultVocab
  , encode
  , newVocab
  , processTextForVocab
  , vocabSize
  ) where

import Data.Char (isAlphaNum, isPunctuation)

import Data.Map.Strict qualified as Map
import Data.Set qualified as Set

data Vocab = Vocab
  { vocabEncode :: !(Map.Map String Int)
  , vocabDecode :: !(Map.Map Int String)
  , vocabWords  :: ![String]
  }
  deriving (Eq, Show)

newVocab :: [String] -> Vocab
newVocab wordList =
  let
    encodeMap = Map.fromList $ zip wordList [0 ..]
    decodeMap = Map.fromList $ zip [0 ..] wordList
   in
    Vocab
      { vocabEncode = encodeMap
      , vocabDecode = decodeMap
      , vocabWords = wordList
      }

encode :: Vocab -> String -> Maybe Int
encode vocab word = Map.lookup word (vocabEncode vocab)

decode :: Vocab -> Int -> Maybe String
decode vocab tokenId = Map.lookup tokenId (vocabDecode vocab)

vocabSize :: Vocab -> Int
vocabSize vocab = length (vocabWords vocab)

defaultVocab :: Vocab
defaultVocab =
  newVocab $
    [ "[PAD]"
    , "[UNK]"
    , "[START]"
    , "[END]"
    , "</s>"
    ]
      ++
      [ "the"
      , "a"
      , "an"
      , "and"
      , "or"
      , "but"
      , "in"
      , "on"
      , "at"
      , "to"
      , "for"
      , "of"
      , "with"
      , "by"
      , "from"
      , "as"
      , "is"
      , "was"
      , "are"
      , "were"
      , "be"
      , "been"
      , "being"
      , "have"
      , "has"
      , "had"
      , "do"
      , "does"
      , "did"
      , "will"
      , "would"
      , "should"
      , "could"
      , "can"
      , "may"
      , "might"
      , "must"
      , "shall"
      , "I"
      , "you"
      , "he"
      , "she"
      , "it"
      , "we"
      , "they"
      , "me"
      , "him"
      , "her"
      , "us"
      , "them"
      , "my"
      , "your"
      , "his"
      , "its"
      , "our"
      , "their"
      , "this"
      , "that"
      , "these"
      , "those"
      , "what"
      , "which"
      , "who"
      , "whom"
      , "whose"
      , "when"
      , "where"
      , "why"
      , "how"
      , "all"
      , "each"
      , "every"
      , "both"
      , "few"
      , "more"
      , "most"
      , "other"
      , "some"
      , "such"
      , "no"
      , "not"
      , "only"
      , "own"
      , "same"
      , "so"
      , "than"
      , "too"
      , "very"
      , "just"
      , "now"
      , "then"
      , "here"
      , "there"
      , "up"
      , "down"
      , "out"
      , "over"
      , "under"
      , "again"
      , "further"
      , "once"
      , "also"
      , "well"
      , "even"
      , "back"
      , "through"
      , "still"
      , "."
      , ","
      , "!"
      , "?"
      , ":"
      , ";"
      , "-"
      , "("
      , ")"
      , "["
      , "]"
      , "{"
      , "}"
      , "'"
      , "\""
      , "/"
      , "\\"
      , "@"
      , "#"
      , "$"
      , "%"
      , "^"
      , "&"
      , "*"
      , "+"
      , "="
      , "hello"
      , "hi"
      , "hey"
      , "goodbye"
      , "bye"
      , "thanks"
      , "thank"
      , "please"
      , "yes"
      , "no"
      , "ok"
      , "okay"
      , "sure"
      , "maybe"
      , "help"
      , "sorry"
      , "User"
      , "Assistant"
      , "user"
      , "assistant"
      ]

processTextForVocab :: [String] -> Set.Set String
processTextForVocab texts =
  let
    allWords = concatMap tokenizeText texts
   in
    Set.fromList allWords

tokenizeText :: String -> [String]
tokenizeText text = concatMap splitWord (words text)

splitWord :: String -> [String]
splitWord [] = []
splitWord str =
  let (alphanum, rest) = span isAlphaNum str
      (punct, remaining) = span isPunctuation rest
      result = filter (not . null) [alphanum, punct]
   in result ++ splitWord remaining
