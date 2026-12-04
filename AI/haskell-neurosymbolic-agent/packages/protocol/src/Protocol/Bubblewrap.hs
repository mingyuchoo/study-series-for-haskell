module Protocol.Bubblewrap
  ( Confinement (..)
  , candidates
  , workingDirectory
  , arguments
  , workspace
  ) where

import Data.Text (Text)

data Confinement = Confinement
  { hidden :: [Text]
  , visible :: [Text]
  }
  deriving stock (Eq, Show)

candidates :: Maybe Text -> [Text]
candidates home = ["/tmp", "/var/tmp", "/run", "/mnt", "/media"] <> maybe [] pure home

workingDirectory :: Text
workingDirectory = "/tmp"

arguments :: Confinement -> Text -> [Text] -> [Text]
arguments confinement command rest =
  [ "--unshare-all"
  , "--die-with-parent"
  , "--new-session"
  , "--ro-bind"
  , "/"
  , "/"
  , "--dev"
  , "/dev"
  , "--proc"
  , "/proc"
  ]
    <> concatMap (\directory -> ["--tmpfs", directory]) confinement.hidden
    <> concatMap (\directory -> ["--ro-bind", directory, directory]) confinement.visible
    <> ["--chdir", workingDirectory, "--", command]
    <> rest

workspace :: Maybe Text -> Text -> Text -> [Text] -> [Text]
workspace home directory command rest =
  [ "--unshare-all"
  , "--die-with-parent"
  , "--new-session"
  , "--ro-bind"
  , "/"
  , "/"
  , "--dev"
  , "/dev"
  , "--proc"
  , "/proc"
  , "--tmpfs"
  , "/tmp"
  , "--tmpfs"
  , "/run"
  ]
    <> maybe [] (\owned -> ["--overlay-src", owned, "--tmp-overlay", owned]) home
    <> ["--bind", directory, directory, "--chdir", directory, "--", command]
    <> rest
