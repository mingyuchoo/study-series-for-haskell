module Main
  ( main
  ) where

import Control.Monad (forM)
import Data.Char (isAlpha, isAlphaNum)
import Data.List (sort)
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath (takeExtension, (</>))
import Test.Hspec (Spec, describe, expectationFailure, hspec, it, shouldBe)

data Token = Token
  { tokenLine :: !Int
  , tokenText :: !String
  }
  deriving (Eq, Show)

data Violation = Violation
  { violationFile :: !FilePath
  , violationLine :: !Int
  }
  deriving (Eq, Show)

ignoredDirs :: [FilePath]
ignoredDirs =
  [ ".git"
  , ".stack-work"
  , "dist-newstyle"
  , "elm-stuff"
  , "node_modules"
  ]

targetExtensions :: [String]
targetExtensions = [".hs", ".elm"]

main :: IO ()
main = hspec architectureSpec

architectureSpec :: Spec
architectureSpec = do
  describe "Architecture rules" $ do
    it "disallows `if ... then ...` expressions in all Haskell and Elm source files" $ do
      files <- findSourceFiles "."
      violations <- concat <$> forM files checkFile
      case violations of
        [] -> pure ()
        vs ->
          expectationFailure $
            unlines $
              "Found forbidden `if ... then ...` expression(s). Use guards or `case ... of` instead:"
                : map formatViolation vs

  describe "if-then-else detector" $ do
    it "detects single-line and multi-line Haskell and Elm `if ... then ...` expressions" $ do
      let sample =
            unlines
              [ "module Sample where"
              , "f x = if x then 1 else 2"
              , "g x ="
              , "  if x"
              , "    then 1"
              , "    else 2"
              ]
      findIfThenViolations sample `shouldBe` [2, 4]

    it "ignores comments, string literals, identifiers, guards, and `case ... of`" $ do
      let sample =
            unlines
              [ "module Sample where"
              , "-- if x then 1 else 2"
              , "{- if x then 1 else 2 -}"
              , "msg = \"if x then 1 else 2\""
              , "elmMsg = \"\"\"if x then 1 else 2\"\"\""
              , "modifyIfThen x"
              , "  | x > 0 = 1"
              , "  | otherwise = 0"
              , "choose b = case b of"
              , "  True  -> 1"
              , "  False -> 0"
              ]
      findIfThenViolations sample `shouldBe` []

formatViolation :: Violation -> String
formatViolation (Violation path lineNo) =
  "  - " <> path <> ":" <> show lineNo

checkFile :: FilePath -> IO [Violation]
checkFile path = do
  content <- readFile path
  pure $ map (Violation path) (findIfThenViolations content)

findSourceFiles :: FilePath -> IO [FilePath]
findSourceFiles dir = do
  entries <- sort <$> listDirectory dir
  nested <- forM entries $ \entry -> do
    let fullPath = case dir of
          "." -> entry
          _   -> dir </> entry
    isDir <- doesDirectoryExist fullPath
    case isDir of
      True
        | entry `elem` ignoredDirs -> pure []
        | otherwise -> findSourceFiles fullPath
      False
        | takeExtension entry `elem` targetExtensions -> pure [fullPath]
        | otherwise -> pure []
  pure (concat nested)

findIfThenViolations :: String -> [Int]
findIfThenViolations = go . tokenize
  where
    go :: [Token] -> [Int]
    go [] = []
    go (Token ln "if" : rest)
      | hasFollowingThen rest = ln : go rest
      | otherwise = go rest
    go (_ : rest) = go rest

    hasFollowingThen :: [Token] -> Bool
    hasFollowingThen []                  = False
    hasFollowingThen (Token _ "|" : _)   = False
    hasFollowingThen remaining           = any ((== "then") . tokenText) remaining

tokenize :: String -> [Token]
tokenize = go 1 True False
  where
    go :: Int -> Bool -> Bool -> String -> [Token]
    go _ _ _ [] = []
    go ln _ _ ('\n' : rest) = go (ln + 1) True False rest
    go ln atStart _ ('\r' : rest) = go ln atStart False rest
    go ln atStart _ (c : rest)
      | c == ' ' || c == '\t' = go ln atStart False rest
    go ln True _ ('#' : rest) =
      let (_, afterLine) = break (== '\n') rest
       in go ln False False afterLine
    go ln _ _ ('{' : '-' : rest) =
      let (ln', afterComment) = skipBlockComment 1 ln rest
       in go ln' False False afterComment
    go ln _ _ ('-' : '-' : rest)
      | isLineComment rest =
          let (_, afterLine) = break (== '\n') rest
           in go ln False False afterLine
    go ln _ _ ('"' : '"' : '"' : rest) =
      let (ln', afterStr) = skipTripleString ln rest
       in go ln' False False afterStr
    go ln _ _ ('"' : rest) =
      let (ln', afterStr) = skipString ln rest
       in go ln' False False afterStr
    go ln _ False ('\'' : '\\' : _ : '\'' : rest) =
      go ln False False rest
    go ln _ False ('\'' : c : '\'' : rest)
      | c /= '\n' = go ln False False rest
    go ln _ _ (c : rest)
      | isIdentStart c =
          let (identRest, remaining) = span isIdentChar rest
           in Token ln (c : identRest) : go ln False True remaining
      | isSymbolChar c =
          let (symRest, remaining) = span isSymbolChar rest
           in Token ln (c : symRest) : go ln False False remaining
      | otherwise =
          go ln False False rest

isLineComment :: String -> Bool
isLineComment str =
  case dropWhile (== '-') str of
    []      -> True
    (c : _) -> not (isSymbolChar c)

skipBlockComment :: Int -> Int -> String -> (Int, String)
skipBlockComment 0 ln rest = (ln, rest)
skipBlockComment _ ln [] = (ln, [])
skipBlockComment depth ln ('{' : '-' : rest) = skipBlockComment (depth + 1) ln rest
skipBlockComment depth ln ('-' : '}' : rest) = skipBlockComment (depth - 1) ln rest
skipBlockComment depth ln ('\n' : rest) = skipBlockComment depth (ln + 1) rest
skipBlockComment depth ln (_ : rest) = skipBlockComment depth ln rest

skipTripleString :: Int -> String -> (Int, String)
skipTripleString ln [] = (ln, [])
skipTripleString ln ('"' : '"' : '"' : rest) = (ln, rest)
skipTripleString ln ('\\' : '\n' : rest) = skipTripleString (ln + 1) rest
skipTripleString ln ('\\' : _ : rest) = skipTripleString ln rest
skipTripleString ln ('\n' : rest) = skipTripleString (ln + 1) rest
skipTripleString ln (_ : rest) = skipTripleString ln rest

skipString :: Int -> String -> (Int, String)
skipString ln [] = (ln, [])
skipString ln ('"' : rest) = (ln, rest)
skipString ln ('\\' : '\n' : rest) = skipString (ln + 1) rest
skipString ln ('\\' : _ : rest) = skipString ln rest
skipString ln ('\n' : rest) = skipString (ln + 1) rest
skipString ln (_ : rest) = skipString ln rest

isIdentStart :: Char -> Bool
isIdentStart c = isAlpha c || c == '_'

isIdentChar :: Char -> Bool
isIdentChar c = isAlphaNum c || c == '_' || c == '\''

isSymbolChar :: Char -> Bool
isSymbolChar c = c `elem` ("!#$%&*+./<=>?@\\^|-~:" :: String)
