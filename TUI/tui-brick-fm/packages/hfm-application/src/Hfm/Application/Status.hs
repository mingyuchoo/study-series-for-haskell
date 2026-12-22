module Hfm.Application.Status
  ( Status (..)
  ) where

import Hfm.Application.Error (FileError)

data Status = Ready
            | UnknownCommand
            | Cancelled
            | SpecialFileUnsupported
            | BinaryPreviewUnsupported
            | InvalidDestination
            | DirectoryCreated
            | FileCreated
            | Copied
            | Moved
            | Deleted
            | DeletionCancelled
            | EditorFinished Int
            | CommandFinished Int
            | InvalidCommand
            | InvalidEditor
            | SettingsSaved
            | SettingsSaveFailed FileError
            | CurrentDirectory FilePath
            | Failed FileError
  deriving (Eq, Show)
