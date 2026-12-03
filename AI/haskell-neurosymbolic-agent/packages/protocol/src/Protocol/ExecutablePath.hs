module Protocol.ExecutablePath
  ( candidates
  , pathVariable
  ) where

import System.FilePath (isRelative, (</>))

isPath :: String -> Bool
isPath = elem '/'

absolute :: FilePath -> FilePath -> FilePath
absolute workingDirectory name
  | isRelative name = workingDirectory <> "/" <> name
  | otherwise = name

splitOnColon :: String -> [String]
splitOnColon value = case break (== ':') value of
  (entry, []) -> [entry]
  (entry, _ : rest) -> entry : splitOnColon rest

searchDirectories :: Maybe String -> [FilePath]
searchDirectories = \case
  Nothing -> []
  Just value ->
    [ directory
    | directory <- splitOnColon value
    , not (null directory)
    , not (isRelative directory)
    ]

candidates :: Maybe String -> FilePath -> String -> [FilePath]
candidates searchPath workingDirectory name
  | null name = []
  | isPath name = [absolute workingDirectory name]
  | otherwise = map (</> name) (searchDirectories searchPath)

pathVariable :: [(String, String)] -> Maybe String
pathVariable = lookup "PATH"
