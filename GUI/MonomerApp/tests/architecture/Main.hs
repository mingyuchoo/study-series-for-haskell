module Main
  ( main
  ) where

import Control.Monad (unless)
import Data.Char (isAlpha, isAlphaNum)
import Data.List (sort)
import System.Directory (doesDirectoryExist, listDirectory)
import System.Exit (exitFailure)
import System.FilePath (takeExtension, (</>))
import System.IO (BufferMode (NoBuffering), hSetBuffering, stdout)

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

data Violation = Violation
  { violationFile :: FilePath
  , violationLine :: Int
  }
  deriving (Eq, Show)

main :: IO ()
main = do
  hSetBuffering stdout NoBuffering
  files <- collectSourceFiles "."
  violations <- concat <$> mapM checkFile (sort files)
  unless (null violations) $ do
    putStrLn "Architecture rule violation: 'if ... then ...' is disallowed."
    putStrLn "Use guards or 'case ... of' instead:"
    mapM_ (putStrLn . formatViolation) violations
    exitFailure
  putStrLn $
    "Architecture checks passed ("
      ++ show (length files)
      ++ " Haskell/Elm source file(s) checked)."

formatViolation :: Violation -> String
formatViolation (Violation path lineNo) =
  "  - " ++ path ++ ":" ++ show lineNo ++ ": disallowed 'if' expression"

collectSourceFiles :: FilePath -> IO [FilePath]
collectSourceFiles dir = do
  entries <- listDirectory dir
  concat <$> mapM (visitEntry dir) entries

visitEntry :: FilePath -> FilePath -> IO [FilePath]
visitEntry parent name
  | name `elem` ignoredDirs = pure []
  | otherwise = do
      let path = case parent of
            "." -> name
            _   -> parent </> name
      isDir <- doesDirectoryExist path
      case isDir of
        True -> collectSourceFiles path
        False
          | takeExtension path `elem` targetExtensions -> pure [path]
          | otherwise -> pure []

checkFile :: FilePath -> IO [Violation]
checkFile path = do
  contents <- readFile path
  pure (findIfViolations path contents)

-- | Scan Haskell/Elm source code for bare `if` keywords outside comments,
-- string literals, character literals, and CPP directives (e.g. `#if`).
findIfViolations :: FilePath -> String -> [Violation]
findIfViolations path = go 1 True
  where
    go :: Int -> Bool -> String -> [Violation]
    go _ _ [] = []
    go lineNo _ ('\n' : rest) = go (lineNo + 1) True rest
    go lineNo atLineStart (' ' : rest) = go lineNo atLineStart rest
    go lineNo atLineStart ('\t' : rest) = go lineNo atLineStart rest
    -- CPP directive at start of line (e.g. `#if`, `#ifdef`)
    go lineNo True ('#' : rest) = skipLineComment lineNo rest
    -- Line comment `-- ...` (Haskell and Elm; avoid operator tokens like `-->`)
    go lineNo _ ('-' : '-' : rest) =
      case dropWhile (== '-') rest of
        (c : rest')
          | isOperatorSymbol c -> go lineNo False rest'
        _ -> skipLineComment lineNo rest
    -- Nested block comment `{- ... -}` (Haskell and Elm)
    go lineNo _ ('{' : '-' : rest) = skipBlockComment lineNo 1 rest
    -- Elm triple-quoted multiline string literal `"""..."""`
    go lineNo _ ('"' : '"' : '"' : rest) = skipTripleString lineNo rest
    -- Double-quoted string literal `"..."`
    go lineNo _ ('"' : rest) = skipString lineNo rest
    -- Character literal `'a'` or `'\n'`
    go lineNo _ ('\'' : '\\' : c : '\'' : rest) =
      let nextLine = case c of
            '\n' -> lineNo + 1
            _    -> lineNo
       in go nextLine False rest
    go lineNo _ ('\'' : c : '\'' : rest)
      | c /= '\n' = go lineNo False rest
    go lineNo _ (c : rest)
      | isIdentStart c =
          let (identTail, afterIdent) = span isIdentChar rest
              ident = c : identTail
           in case ident of
                "if" -> Violation path lineNo : go lineNo False afterIdent
                _    -> go lineNo False afterIdent
      | otherwise = go lineNo False rest

    skipLineComment :: Int -> String -> [Violation]
    skipLineComment lineNo s =
      case dropWhile (/= '\n') s of
        []           -> []
        '\n' : rest' -> go (lineNo + 1) True rest'
        _            -> []

    skipBlockComment :: Int -> Int -> String -> [Violation]
    skipBlockComment _ _ [] = []
    skipBlockComment lineNo depth ('{' : '-' : rest) =
      skipBlockComment lineNo (depth + 1) rest
    skipBlockComment lineNo depth ('-' : '}' : rest)
      | depth <= 1 = go lineNo False rest
      | otherwise = skipBlockComment lineNo (depth - 1) rest
    skipBlockComment lineNo depth ('\n' : rest) =
      skipBlockComment (lineNo + 1) depth rest
    skipBlockComment lineNo depth (_ : rest) =
      skipBlockComment lineNo depth rest

    skipTripleString :: Int -> String -> [Violation]
    skipTripleString _ [] = []
    skipTripleString lineNo ('"' : '"' : '"' : rest) = go lineNo False rest
    skipTripleString lineNo ('\\' : '\n' : rest) =
      skipTripleString (lineNo + 1) rest
    skipTripleString lineNo ('\\' : _ : rest) =
      skipTripleString lineNo rest
    skipTripleString lineNo ('\n' : rest) =
      skipTripleString (lineNo + 1) rest
    skipTripleString lineNo (_ : rest) =
      skipTripleString lineNo rest

    skipString :: Int -> String -> [Violation]
    skipString _ [] = []
    skipString lineNo ('"' : rest) = go lineNo False rest
    skipString lineNo ('\\' : '\n' : rest) = skipString (lineNo + 1) rest
    skipString lineNo ('\\' : _ : rest) = skipString lineNo rest
    skipString lineNo ('\n' : rest) = skipString (lineNo + 1) rest
    skipString lineNo (_ : rest) = skipString lineNo rest

isIdentStart :: Char -> Bool
isIdentStart c = isAlpha c || c == '_'

isIdentChar :: Char -> Bool
isIdentChar c = isAlphaNum c || c == '_' || c == '\''

isOperatorSymbol :: Char -> Bool
isOperatorSymbol c = c `elem` ("!#$%&*+./<=>?@\\^|~:" :: String)
