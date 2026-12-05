module Main
  ( main
  ) where

import Data.Char (isAlphaNum)
import Data.List (intercalate, sort)

import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath (takeExtension, (</>))
import System.IO (hSetEncoding, stdout, utf8)

import Test.Hspec

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hspec spec

spec :: Spec
spec =
  describe "Architecture rules" $ do
    it "Haskell 및 Elm 소스 코드에서 if ... then ... 구문을 사용하지 않는다" $ do
      files <- collectSourceFiles "."
      violations <- concat <$> traverse findIfViolations files
      case violations of
        [] -> pure ()
        vs ->
          expectationFailure
            $ "if ... then ... 구문 대신 Guard 또는 case ... of를 사용하세요:\n"
              <> intercalate "\n" (map formatViolation vs)

    describe "scanIfLines" $ do
      it "if ... then ... else 표현식의 줄 번호를 검출한다" $
        scanIfLines 1 True False "f x =\n  if x then 1 else 2\n" `shouldBe` [2]

      it "주석과 문자열 리터럴 안의 if는 무시한다" $
        scanIfLines
          1
          True
          False
          ( unlines
              [ "-- if x then 1 else 2"
              , "{- if y then 3 else 4 -}"
              , "msg = \"if z then a else b\""
              , "modify' = verify"
              ]
          )
          `shouldBe` []

data Violation = Violation
  { violationFile :: FilePath
  , violationLine :: Int
  }

formatViolation :: Violation -> String
formatViolation v =
  "  - " <> violationFile v <> ":" <> show (violationLine v)

ignoredDirs :: [FilePath]
ignoredDirs =
  [ ".git"
  , ".stack-work"
  , "dist-newstyle"
  , "elm-stuff"
  , "node_modules"
  ]

sourceExtensions :: [String]
sourceExtensions = [".hs", ".elm"]

collectSourceFiles :: FilePath -> IO [FilePath]
collectSourceFiles dir = do
  entries <- sort <$> listDirectory dir
  concat <$> traverse visit entries
  where
    visit entry
      | entry `elem` ignoredDirs = pure []
      | otherwise = do
          let path = dir </> entry
          isDir <- doesDirectoryExist path
          case isDir of
            True  -> collectSourceFiles path
            False -> pure (selectSourceFile path)

    selectSourceFile path
      | takeExtension path `elem` sourceExtensions = [path]
      | otherwise = []

findIfViolations :: FilePath -> IO [Violation]
findIfViolations path = do
  content <- readFile path
  pure $ map (Violation path) (scanIfLines 1 True False content)

-- | Scan Haskell/Elm source text for the reserved keyword @if@, ignoring
-- line comments, nested block comments, string literals, char literals,
-- and CPP directives at the start of a line.
scanIfLines :: Int -> Bool -> Bool -> String -> [Int]
scanIfLines _ _ _ [] = []
scanIfLines line _ _ ('\n' : rest) =
  scanIfLines (line + 1) True False rest
scanIfLines line _ _ ('{' : '-' : rest) =
  skipBlockComment 1 line rest
scanIfLines line _ _ ('-' : '-' : rest)
  | isLineComment rest = skipLineComment line rest
scanIfLines line True _ ('#' : rest) =
  skipLineComment line rest
scanIfLines line _ _ ('"' : rest) =
  skipString line rest
scanIfLines line _ prevIdent ('\'' : rest)
  | not prevIdent = skipChar line rest
scanIfLines line _ _ (c : rest)
  | isIdentStart c =
      let (identRest, remaining) = span isIdentChar rest
          token = c : identRest
       in emitIf line token <> scanIfLines line False True remaining
  | otherwise =
      scanIfLines line False False rest

emitIf :: Int -> String -> [Int]
emitIf line "if" = [line]
emitIf _ _       = []

isLineComment :: String -> Bool
isLineComment []      = True
isLineComment (c : _) = c `notElem` ("!#$%&*+./<=>?@\\^|~:?" :: String)

isIdentStart :: Char -> Bool
isIdentStart c = isAlphaNum c || c == '_'

isIdentChar :: Char -> Bool
isIdentChar c = isAlphaNum c || c == '_' || c == '\''

skipLineComment :: Int -> String -> [Int]
skipLineComment line rest =
  case dropWhile (/= '\n') rest of
    []            -> []
    ('\n' : rem') -> scanIfLines (line + 1) True False rem'
    rem'          -> scanIfLines line False False rem'

skipBlockComment :: Int -> Int -> String -> [Int]
skipBlockComment 0 line rest = scanIfLines line False False rest
skipBlockComment _ _ [] = []
skipBlockComment depth line ('\n' : rest) =
  skipBlockComment depth (line + 1) rest
skipBlockComment depth line ('{' : '-' : rest) =
  skipBlockComment (depth + 1) line rest
skipBlockComment depth line ('-' : '}' : rest) =
  skipBlockComment (depth - 1) line rest
skipBlockComment depth line (_ : rest) =
  skipBlockComment depth line rest

skipString :: Int -> String -> [Int]
skipString _ [] = []
skipString line ('\\' : '\n' : rest) = skipString (line + 1) rest
skipString line ('\\' : _ : rest) = skipString line rest
skipString line ('"' : rest) = scanIfLines line False False rest
skipString line ('\n' : rest) = skipString (line + 1) rest
skipString line (_ : rest) = skipString line rest

skipChar :: Int -> String -> [Int]
skipChar _ [] = []
skipChar line ('\\' : _ : rest) = skipChar line rest
skipChar line ('\'' : rest) = scanIfLines line False False rest
skipChar line ('\n' : rest) = scanIfLines (line + 1) True False rest
skipChar line (_ : rest) = skipChar line rest
