module Application.Settings
  ( Sandboxing (..)
  , Settings (..)
  , LeanProject (..)
  , parse
  , executable
  , executableVariable
  ) where

import Application.Contexts.KeepHistory (Keeping (Forgotten, Kept))
import Data.Bifunctor (bimap)
import Data.Char (toUpper)
import Data.List (isPrefixOf)
import Data.Maybe (fromMaybe)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Reasoning.Library (Library)
import Reasoning.Library qualified as Library
import Text.Read (readMaybe)

data Sandboxing
  = Sandboxed
  | Unsandboxed
  deriving stock (Eq, Show)

data LeanProject = LeanProject
  { directory :: String
  , imports :: [Library]
  }
  deriving stock (Eq, Show)

data Settings = Settings
  { directory :: Maybe String
  , home :: Maybe String
  , executables :: [(Provider, String)]
  , workers :: Maybe Int
  , checkTimeout :: Maybe Double
  , history :: Keeping
  , sandbox :: Sandboxing
  , shell :: String
  , leanExecutable :: String
  , leanProject :: Either Error (Maybe LeanProject)
  }
  deriving stock (Eq, Show)

variable :: String -> String
variable = ("HASKELL_AGENT_" <>)

executableVariable :: Provider -> String
executableVariable provider =
  variable (map toUpper (Text.unpack (Provider.name provider)) <> "_EXECUTABLE")

defaultExecutable :: Provider -> String
defaultExecutable = \case
  Provider.Antigravity -> "agy"
  provider -> Text.unpack (Provider.name provider)

executable :: Settings -> Provider -> String
executable settings provider =
  fromMaybe (defaultExecutable provider) (lookup provider settings.executables)

nonEmpty :: Maybe String -> Maybe String
nonEmpty = \case
  Just value | not (null value) -> Just value
  _ -> Nothing

requested :: [String] -> Maybe String -> Maybe (Maybe String)
requested arguments configured = case arguments of
  [] -> Just configured
  [path] | not (null path) && not ("-" `isPrefixOf` path) -> Just (Just path)
  _ -> Nothing

leanProject :: Maybe String -> Maybe String -> Either Error (Maybe LeanProject)
leanProject project imports = case project of
  Nothing -> Right Nothing
  Just directory ->
    bimap
      (Error.VerifierFailed . ((Text.pack (variable "LEAN_IMPORTS") <> ": ") <>))
      (\chosen -> Just LeanProject {directory, imports = chosen})
      (Library.parse (Text.pack (fromMaybe "Mathlib" imports)))

parse :: [String] -> (String -> Maybe String) -> Maybe Settings
parse arguments environment = configured <$> requested arguments (setting "WORKDIR")
  where
    setting = nonEmpty . environment . variable
    number :: (Read a) => String -> Maybe a
    number name = environment (variable name) >>= readMaybe
    configured directory =
      Settings
        { directory
        , home = setting "HOME"
        , executables =
            [ (provider, chosen)
            | provider <- Provider.all
            , Just chosen <- [nonEmpty (environment (executableVariable provider))]
            ]
        , workers = case number "DOMAINS" of
            Just count | count >= 0 -> Just count
            _ -> Nothing
        , checkTimeout = case number "CHECK_TIMEOUT" of
            Just seconds | seconds > 0 -> Just seconds
            _ -> Nothing
        , history = keeping (environment (variable "HISTORY"))
        , sandbox = sandboxing (environment (variable "SANDBOX"))
        , shell = fromMaybe "/bin/sh" (nonEmpty (environment "SHELL"))
        , leanExecutable = fromMaybe "lean" (setting "LEAN_EXECUTABLE")
        , leanProject = leanProject (setting "LEAN_PROJECT") (setting "LEAN_IMPORTS")
        }

keeping :: Maybe String -> Keeping
keeping chosen
  | chosen == Just "off" = Forgotten
  | otherwise = Kept

sandboxing :: Maybe String -> Sandboxing
sandboxing chosen
  | chosen == Just "off" = Unsandboxed
  | otherwise = Sandboxed
