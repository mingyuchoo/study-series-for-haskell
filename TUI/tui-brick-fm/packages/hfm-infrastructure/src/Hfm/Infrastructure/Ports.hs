module Hfm.Infrastructure.Ports
  ( capture
  , formatFileError
  , ioFileSystem
  , ioProcesses
  ) where

import Control.Exception (IOException, try)

import Data.Text qualified

import Hfm.Application.Effects.Ports
import Hfm.Application.Error
import Hfm.Infrastructure.FileSystem qualified as FS
import Hfm.Infrastructure.Process qualified as Process
import Hfm.Infrastructure.SafeFile (readRegularFile)

import System.Directory qualified as Directory
import System.IO.Error (isDoesNotExistError, isPermissionError)

formatFileError :: IOException -> FileError
formatFileError e
  | isDoesNotExistError e = Missing
  | isPermissionError e = PermissionDenied
  | otherwise = FileFailure (Data.Text.pack (show e))

capture :: IO a -> IO (Either FileError a)
capture action = either (Left . formatFileError) Right <$> try action

ioFileSystem :: FileSystem IO
ioFileSystem = FileSystem
  { readEntries = \hidden path -> capture (FS.readEntries hidden path)
  , canonicalizePath = capture . Directory.canonicalizePath
  , doesDirectoryExist = capture . Directory.doesDirectoryExist
  , readPreview = capture . readRegularFile 65536
  , copyEntry = \source target -> capture (FS.copyEntry source target)
  , moveEntry = \source target -> capture (FS.moveEntry source target)
  , deleteEntry = capture . FS.deleteEntry
  , makeDirectory = capture . FS.makeDirectory
  , makeFile = capture . FS.makeFile
  }

ioProcesses :: Processes IO
ioProcesses = Processes
  { editFile = \editor cwd path -> capture (Process.editFile editor cwd path)
  , runCommand = \cwd command -> capture (Process.runCommand cwd command)
  }
