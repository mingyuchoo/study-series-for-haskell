module Main (main) where

import Control.Monad (filterM)
import Data.Char (isAlphaNum, isSpace)
import Data.Foldable (for_)
import Data.List (isInfixOf, isPrefixOf, sort, stripPrefix, tails, (\\))
import Data.Maybe (fromMaybe)
import System.Directory
  ( doesDirectoryExist
  , doesFileExist
  , getCurrentDirectory
  , listDirectory
  )
import System.FilePath (takeDirectory, takeExtension, (</>))
import System.IO (readFile')
import Test.Tasty (defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

data Stanza = Stanza
  { kind :: String
  , name :: String
  , fields :: [(String, String)]
  }

prefix :: String
prefix = "haskell-agent"

packagesRoot :: FilePath
packagesRoot = "packages"

workspaceFile :: FilePath
workspaceFile = "cabal.project"

workspaceMembers :: [String]
workspaceMembers = ["packages/*/*.cabal", "tests/architecture/*.cabal", "bench/*.cabal"]

domain :: [String]
domain = ["kernel", "identity", "chat", "reasoning"]

allowed :: [(String, [String])]
allowed =
  [ ("kernel", ["text"])
  , ("identity", ["kernel", "text"])
  , ("chat", ["kernel", "text"])
  , ("reasoning", ["kernel", "text"])
  , ("protocol", domain <> ["aeson", "bytestring", "filepath", "text", "time"])
  , ("testkit", ["kernel", "tasty-hunit", "text"])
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

data Package = Package
  { directory :: String
  , title :: String
  , stanzas :: [Stanza]
  }

packageTitle :: String -> String
packageTitle directory
  | directory == compositionRoot = prefix
  | otherwise = prefix <> "-" <> directory

topLevel :: [String] -> [(String, String)]
topLevel = parseFields . takeWhile (\line -> ':' `elem` line || indentation line > 0)

readPackage :: FilePath -> String -> IO Package
readPackage root directory = do
  contents <- filter (not . null . trim) . lines <$> readFile' file
  pure
    Package
      { directory
      , title = fromMaybe "" (lookup "name" (topLevel contents))
      , stanzas = parseStanzas contents
      }
  where
    file = root </> packagesRoot </> directory </> packageTitle directory <> ".cabal"

readPackages :: FilePath -> IO [Package]
readPackages root = do
  entries <- sort <$> listDirectory (root </> packagesRoot)
  directories <- filterM (doesDirectoryExist . ((root </> packagesRoot) </>)) entries
  traverse (readPackage root) directories

findRoot :: FilePath -> IO FilePath
findRoot directory = do
  found <- doesFileExist (directory </> workspaceFile)
  let parent = takeDirectory directory
      climb
        | found = pure directory
        | parent == directory =
            fail (workspaceFile <> " was not found above the working directory")
        | otherwise = findRoot parent
  climb

ofKind :: String -> [Stanza] -> [Stanza]
ofKind wanted = filter (\stanza -> stanza.kind == wanted)

dependencies :: Stanza -> [String]
dependencies stanza =
  [ fromMaybe entry (stripPrefix (prefix <> "-") entry)
  | piece <- splitOn ',' (fromMaybe "" (lookup "build-depends" stanza.fields))
  , entry <- take 1 (words piece)
  ]

libraries :: [Package] -> [Package]
libraries = filter (not . null . ofKind "library" . (.stanzas))

declared :: [Package] -> String -> [String]
declared packages wanted =
  concat
    [ dependencies stanza
    | package <- packages
    , package.directory == wanted
    , stanza <- ofKind "library" package.stanzas
    ]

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

librarySources :: FilePath -> String -> IO [FilePath]
librarySources root package = sourceFiles (root </> packagesRoot </> package </> "src")

allSources :: FilePath -> IO [FilePath]
allSources root = concat <$> traverse (sourceFiles . (root </>)) [packagesRoot, "tests", "bench"]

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

offenders :: (String -> Bool) -> [FilePath] -> IO [FilePath]
offenders broken = filterM (fmap broken . readFile')

main :: IO ()
main = do
  root <- getCurrentDirectory >>= findRoot
  packages <- readPackages root
  workspace <- map trim . lines <$> readFile' (root </> workspaceFile)
  defaultMain $
    testGroup
      "architecture"
      [ testGroup
          "workspace"
          [ testCase "the project lists every member" $
              assertEqual "missing members" [] (workspaceMembers \\ workspace)
          , testCase "every package is named after its directory" $
              for_ packages $ \package ->
                assertEqual (package.directory <> " name") (packageTitle package.directory) package.title
          , testCase "the composition root is the only package without a library" $
              assertEqual
                "packages without a library"
                [compositionRoot]
                (map (.directory) packages \\ map (.directory) (libraries packages))
          ]
      , testGroup
          "dependencies"
          [ testCase "every library has a rule" $
              assertEqual
                "registered libraries"
                (sort (map fst allowed))
                (map (.directory) (libraries packages))
          , testCase "dependencies point inward" $
              for_ allowed $ \(package, permitted) ->
                assertEqual
                  (package <> " unexpected dependencies")
                  []
                  (declared packages package \\ permitted)
          , testCase "bounded contexts are independent" $
              for_ domain $ \package ->
                assertEqual
                  (package <> " couples to")
                  []
                  ( filter
                      (\dependency -> dependency /= "kernel" && dependency `elem` domain)
                      (declared packages package)
                  )
          , testCase "composition root is the only public executable" $ do
              let executables =
                    [ (package.directory, stanza)
                    | package <- packages
                    , stanza <- ofKind "executable" package.stanzas
                    ]
                  public =
                    filter (\(_, stanza) -> lookup "scope" stanza.fields /= Just "private") executables
              withApp <-
                filterM
                  (\package -> doesDirectoryExist (root </> packagesRoot </> package </> "app"))
                  (map (.directory) packages)
              assertEqual
                "public executables"
                [(compositionRoot, prefix)]
                (map (fmap (.name)) public)
              assertEqual "packages with an app directory" [compositionRoot] withApp
          ]
      , testGroup
          "purity"
          [ testCase "pure layers have no effectful dependencies" $
              for_ pureLayers $ \package ->
                assertEqual
                  (package <> " effectful dependencies")
                  []
                  (filter (`elem` effectful) (declared packages package))
          , testCase "pure layers have no effects or mutable state" $ do
              sources <- concat <$> traverse (librarySources root) pureLayers
              found <- offenders mentionsEffects sources
              assertBool "pure layers have sources" (not (null sources))
              assertEqual "modules with effects" [] found
          , testCase "library modules have export lists" $ do
              sources <- concat <$> traverse (librarySources root . fst) allowed
              missing <- offenders (not . hasExportList) sources
              assertEqual "modules without an export list" [] missing
          , testCase "sources have no comments" $ do
              sources <- allSources root
              found <- offenders hasComment sources
              assertEqual "modules with comments" [] found
          ]
      ]
