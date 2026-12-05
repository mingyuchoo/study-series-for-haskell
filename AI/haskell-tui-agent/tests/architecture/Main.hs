module Main (main) where

import Control.Monad (filterM)
import Data.Char (isAlphaNum, isSpace)
import Data.Foldable (for_)
import Data.List (isInfixOf, isPrefixOf, sort, tails, (\\))
import Data.Maybe (fromMaybe)
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath (takeExtension, (</>))
import System.IO (readFile')
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

data Stanza = Stanza
  { kind :: String
  , name :: String
  , fields :: [(String, String)]
  }

packageName :: String
packageName = "haskell-agent"

packagesRoot :: FilePath
packagesRoot = "packages"

domain :: [String]
domain = ["kernel", "identity", "chat"]

allowed :: [(String, [String])]
allowed =
  [ ("kernel", ["text"])
  , ("identity", ["kernel", "text"])
  , ("chat", ["kernel", "text"])
  , ("protocol", domain <> ["aeson", "bytestring", "text"])
  , ("application", domain <> ["text"])
  ,
    ( "infrastructure"
    , domain
        <> [ "protocol"
           , "application"
           , "aeson"
           , "async"
           , "bytestring"
           , "deepseq"
           , "directory"
           , "filepath"
           , "parallel"
           , "process"
           , "stm"
           , "text"
           , "time"
           , "transformers"
           , "unix"
           ]
    )
  , ("presentation", domain <> ["containers", "text", "vty"])
  ]

effectful :: [String]
effectful =
  [ "async"
  , "directory"
  , "infrastructure"
  , "process"
  , "stm"
  , "unix"
  , "vty-crossplatform"
  , "vty-unix"
  ]

pureLayers :: [String]
pureLayers = domain <> ["protocol", "application", "presentation"]

effectTokens :: [String]
effectTokens =
  [ "IO"
  , "IORef"
  , "MVar"
  , "TVar"
  , "STM"
  , "ST"
  , "STRef"
  , "unsafePerformIO"
  , "unsafeDupablePerformIO"
  , "unsafeInterleaveIO"
  , "unsafeCoerce"
  , "trace"
  ]

compositionRoot :: String
compositionRoot = "main"

indentation :: String -> Int
indentation = length . takeWhile (== ' ')

trim :: String -> String
trim = dropWhile isSpace . reverse . dropWhile isSpace . reverse

splitOn :: Char -> String -> [String]
splitOn separator text = case break (== separator) text of
  (piece, []) -> [piece]
  (piece, _ : rest) -> piece : splitOn separator rest

parseFields :: [String] -> [(String, String)]
parseFields = \case
  [] -> []
  line : rest
    | (label, ':' : value) <- break (== ':') (trim line)
    , all (\character -> isAlphaNum character || character == '-') label ->
        let (continued, others) = span (\next -> indentation next > indentation line) rest
         in (label, unwords (map trim (value : continued))) : parseFields others
    | otherwise -> parseFields rest

parseStanzas :: [String] -> [Stanza]
parseStanzas = \case
  [] -> []
  line : rest
    | isHeader line ->
        let (body, others) = break startsStanza rest
            (kind, title) = break isSpace line
         in Stanza {kind, name = trim title, fields = parseFields body} : parseStanzas others
    | otherwise -> parseStanzas rest
  where
    startsStanza line = not (null line) && indentation line == 0
    isHeader line = startsStanza line && ':' `notElem` line

readStanzas :: IO [Stanza]
readStanzas =
  parseStanzas . filter (not . null . trim) . lines <$> readFile' (packageName <> ".cabal")

ofKind :: String -> [Stanza] -> [Stanza]
ofKind wanted = filter (\stanza -> stanza.kind == wanted)

dependencies :: Stanza -> [String]
dependencies stanza =
  [ fromMaybe entry (stripPrefix (packageName <> ":") entry)
  | piece <- splitOn ',' (fromMaybe "" (lookup "build-depends" stanza.fields))
  , entry <- take 1 (words piece)
  ]
  where
    stripPrefix prefix text
      | prefix `isPrefixOf` text = Just (drop (length prefix) text)
      | otherwise = Nothing

library :: [Stanza] -> String -> Stanza
library stanzas wanted =
  case filter (\stanza -> stanza.name == wanted) (ofKind "library" stanzas) of
    found : _ -> found
    [] -> Stanza {kind = "library", name = wanted, fields = []}

sourceFiles :: FilePath -> IO [FilePath]
sourceFiles directory = doesDirectoryExist directory >>= collect
  where
    collect exists
      | not exists = pure []
      | otherwise = do
          entries <- map (directory </>) . sort <$> listDirectory directory
          nested <- filterM doesDirectoryExist entries
          deeper <- concat <$> traverse sourceFiles nested
          pure (filter ((== ".hs") . takeExtension) entries <> deeper)

librarySources :: String -> IO [FilePath]
librarySources package = sourceFiles (packagesRoot </> package </> "src")

allSources :: IO [FilePath]
allSources = concat <$> traverse sourceFiles [packagesRoot, "tests", "bench"]

tokens :: String -> [String]
tokens text = case dropWhile (not . isToken) text of
  [] -> []
  rest -> let (token, others) = span isToken rest in token : tokens others
  where
    isToken character = isAlphaNum character || character `elem` ['_', '\'', '.']

mentionsEffects :: String -> Bool
mentionsEffects source = any (any (`elem` effectTokens) . splitOn '.') (tokens source)

hasExportList :: String -> Bool
hasExportList source = case dropWhile (not . ("module " `isPrefixOf`)) (lines source) of
  [] -> False
  header -> "(" `isInfixOf` unwords (takeUntil endsHeader header)
  where
    endsHeader line = "where" `elem` words line
    takeUntil done = \case
      [] -> []
      line : rest
        | done line -> [line]
        | otherwise -> line : takeUntil done rest

withoutStrings :: String -> String
withoutStrings = \case
  [] -> []
  '"' : rest -> withoutStrings (skipString rest)
  character : rest -> character : withoutStrings rest
  where
    skipString = \case
      [] -> []
      '\\' : _ : rest -> skipString rest
      '"' : rest -> rest
      _ : rest -> skipString rest

hasComment :: String -> Bool
hasComment source = any commented (lines source)
  where
    commented line = any opensComment (tails (withoutStrings line))
    opensComment = \case
      '-' : '-' : rest -> all (\character -> isSpace character || character == '-') (take 1 rest)
      '{' : '-' : rest -> take 1 rest `notElem` ["#", "@"]
      _ -> False

stripLiterals :: Bool -> String -> String
stripLiterals prevIdent = \case
  [] -> []
  '"' : rest -> ' ' : stripLiterals False (skipString rest)
  '\'' : rest
    | not prevIdent
    , Just after <- skipChar rest ->
        ' ' : stripLiterals False after
  character : rest ->
    character : stripLiterals (isWordChar character) rest
  where
    skipString = \case
      [] -> []
      '\\' : character : rest
        | isSpace character -> skipString (skipGap rest)
        | otherwise -> skipString rest
      '"' : rest -> rest
      _ : rest -> skipString rest
    skipGap rest = case dropWhile isSpace rest of
      '\\' : after -> after
      other -> other
    skipChar = \case
      '\\' : _ : rest -> case dropWhile (`notElem` ['\'', '\n']) rest of
        '\'' : after -> Just after
        _ -> Nothing
      character : '\'' : after
        | character /= '\n' -> Just after
      _ -> Nothing

isWordChar :: Char -> Bool
isWordChar character = isAlphaNum character || character `elem` ['_', '\'']

codeWords :: String -> [String]
codeWords text = case dropWhile (not . isWordChar) text of
  [] -> []
  rest -> let (word, others) = span isWordChar rest in word : codeWords others

hasIfExpression :: String -> Bool
hasIfExpression source = "if" `elem` codeWords (stripLiterals False source)

offenders :: (String -> Bool) -> [FilePath] -> IO [FilePath]
offenders broken = filterM (fmap broken . readFile')

main :: IO ()
main = do
  stanzas <- readStanzas
  let declared = dependencies . library stanzas
  defaultMain $
    testGroup
      "architecture"
      [ testGroup
          "dependencies"
          [ testCase "every library has a rule" $
              assertEqual
                "registered libraries"
                (sort (map fst allowed))
                (sort (map (.name) (ofKind "library" stanzas)))
          , testCase "dependencies point inward" $
              for_ allowed $ \(package, permitted) ->
                assertEqual (package <> " unexpected dependencies") [] (declared package \\ permitted)
          , testCase "bounded contexts are independent" $
              for_ domain $ \package ->
                assertEqual
                  (package <> " couples to")
                  []
                  ( filter
                      (\dependency -> dependency /= "kernel" && dependency `elem` domain)
                      (declared package)
                  )
          , testCase "composition root is the only public executable" $ do
              let executables = ofKind "executable" stanzas
                  public = filter (\stanza -> lookup "scope" stanza.fields /= Just "private") executables
              packages <- listDirectory packagesRoot
              withApp <-
                filterM (\package -> doesDirectoryExist (packagesRoot </> package </> "app")) packages
              assertEqual "public executables" [packageName] (map (.name) public)
              assertEqual "packages with an app directory" [compositionRoot] (sort withApp)
              for_ (ofKind "library" stanzas) $ \stanza ->
                assertEqual
                  (stanza.name <> " visibility")
                  (Just "private")
                  (lookup "visibility" stanza.fields)
          ]
      , testGroup
          "purity"
          [ testCase "pure layers have no effectful dependencies" $
              for_ pureLayers $ \package ->
                assertEqual
                  (package <> " effectful dependencies")
                  []
                  (filter (`elem` effectful) (declared package))
          , testCase "pure layers have no effects or mutable state" $ do
              sources <- concat <$> traverse librarySources pureLayers
              found <- offenders mentionsEffects sources
              assertBool "pure layers have sources" (not (null sources))
              assertEqual "modules with effects" [] found
          , testCase "library modules have export lists" $ do
              sources <- concat <$> traverse (librarySources . fst) allowed
              missing <- offenders (not . hasExportList) sources
              assertEqual "modules without an export list" [] missing
          , testCase "sources have no comments" $ do
              sources <- allSources
              found <- offenders hasComment sources
              assertEqual "modules with comments" [] found
          , testCase "sources have no if-then-else" $ do
              sources <- allSources
              found <- offenders hasIfExpression sources
              assertEqual "modules with if-then-else" [] found
          ]
      ]
