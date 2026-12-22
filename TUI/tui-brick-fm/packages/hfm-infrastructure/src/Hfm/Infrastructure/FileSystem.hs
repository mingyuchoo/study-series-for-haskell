{-# LANGUAGE CPP #-}

module Hfm.Infrastructure.FileSystem
  ( Entry (..)
  , EntryKind (..)
  , copyEntry
  , deleteEntry
  , destinationFor
  , makeDirectory
  , makeFile
  , moveEntry
  , pathExists
  , readEntries
  ) where

import Control.Exception (IOException, catch, onException, throwIO)
import Control.Monad (forM, unless, when)

import Hfm.Domain.Entry
import Hfm.Domain.PathPolicy (destinationPath, isWithin, requestedPath)
import Hfm.Infrastructure.SafeFile
  ( copyDirectoryWith
  , copyRegularFile
  , createEmptyFile
  , removeTree
  )

import System.Directory
  ( canonicalizePath
  , createDirectory
  , doesDirectoryExist
  , listDirectory
  , renamePath
  )
import System.FilePath (equalFilePath, isAbsolute, normalise, takeDirectory, (</>))
import System.IO.Error (isDoesNotExistError)
#if defined(mingw32_HOST_OS)
import Data.Bits ((.&.))
import System.Directory (createDirectoryLink, createFileLink, getSymbolicLinkTarget)
import System.Win32.File
  ( WIN32_FILE_ATTRIBUTE_DATA (..)
  , fILE_ATTRIBUTE_DIRECTORY
  , fILE_ATTRIBUTE_REPARSE_POINT
  , getFileAttributes
  , getFileAttributesExStandard
  )
#else
import System.Posix.Files
  ( createSymbolicLink
  , fileSize
  , getSymbolicLinkStatus
  , isDirectory
  , isRegularFile
  , isSymbolicLink
  , readSymbolicLink
  )
#endif

entryInfo :: FilePath -> IO (EntryKind, Integer)
#if defined(mingw32_HOST_OS)
entryInfo path = do
  status <- getFileAttributesExStandard path
  let attributes = fadFileAttributes status
      kind | attributes .&. fILE_ATTRIBUTE_REPARSE_POINT /= 0 = SymbolicLink
           | attributes .&. fILE_ATTRIBUTE_DIRECTORY /= 0 = Directory
           | otherwise = RegularFile
  pure (kind, fromIntegral (fadFileSize status))
#else
entryInfo path = do
  status <- getSymbolicLinkStatus path
  let kind | isSymbolicLink status = SymbolicLink
           | isDirectory status = Directory
           | isRegularFile status = RegularFile
           | otherwise = Special
  pure (kind, fromIntegral (fileSize status))
#endif

pathExists :: FilePath -> IO Bool
pathExists path = (entryInfo path >> pure True) `catch` missing
  where
    missing :: IOException -> IO Bool
    missing e | isDoesNotExistError e = pure False
              | otherwise = throwIO e

readEntries :: Bool -> FilePath -> IO [Entry]
readEntries showHidden dir = do
  names <- listDirectory dir
  entries <- forM (visibleNames showHidden names) $ \name -> do
    (kind, size) <- entryInfo (dir </> name)
    pure (Entry name kind size)
  let root = isAbsolute dir && equalFilePath (normalise dir) (takeDirectory (normalise dir))
      parent = [Entry ".." Parent 0 | not root]
  pure (parent ++ sortEntries entries)
destinationFor :: FilePath -> FilePath -> FilePath -> IO FilePath
destinationFor cwd source input = do
  let requested = requestedPath cwd input
  isDir <- doesDirectoryExist requested
  pure (destinationPath source requested isDir)

ensureVacant :: FilePath -> FilePath -> IO ()
ensureVacant source target = do
  when (equalFilePath source target) $
    ioError (userError "원본과 대상 경로가 같습니다")
  occupied <- pathExists target
  when occupied $ ioError (userError "대상 경로가 이미 존재합니다")
  targetParent <- doesDirectoryExist (takeDirectory target)
  unless targetParent $ ioError (userError "대상 상위 디렉터리가 없습니다")
  sourceDir <- doesDirectoryExist source
  when sourceDir $ do
    (kind, _) <- entryInfo source
    unless (kind == SymbolicLink) $ do
      base <- canonicalizePath source
      parent <- canonicalizePath (takeDirectory target)
      when (isWithin base parent) $
        ioError (userError "디렉터리를 자기 내부로 복사하거나 이동할 수 없습니다")

copyEntry :: FilePath -> FilePath -> IO ()
copyEntry source target = ensureVacant source target >> copyTree source target

copyTree :: FilePath -> FilePath -> IO ()
copyTree source target = do
  (kind, _) <- entryInfo source
  case kind of
    SymbolicLink -> copyLink source target
    Directory -> copyDirectoryWith source target $
      -- Clean up only here, once this copy owns the target. If creating it
      -- failed, whatever is there belongs to someone else.
      copyChildren `onException` deleteEntry target
    RegularFile -> copyRegularFile source target
    _ -> ioError (userError "특수 파일은 복사할 수 없습니다")
  where
    copyChildren = do
      names <- listDirectory source
      mapM_ (\name -> copyTree (source </> name) (target </> name)) names

copyLink :: FilePath -> FilePath -> IO ()
#if defined(mingw32_HOST_OS)
copyLink source target = do
  linkTarget <- getSymbolicLinkTarget source
  directory <- isDirectoryLink source
  case directory of
    True  -> createDirectoryLink linkTarget target
    False -> createFileLink linkTarget target

isDirectoryLink :: FilePath -> IO Bool
isDirectoryLink path = (/= 0) . (.&. fILE_ATTRIBUTE_DIRECTORY) <$> getFileAttributes path
#else
copyLink source target = readSymbolicLink source >>= (`createSymbolicLink` target)
#endif

moveEntry :: FilePath -> FilePath -> IO ()
moveEntry source target = ensureVacant source target >> renamePath source target

deleteEntry :: FilePath -> IO ()
deleteEntry = removeTree

makeDirectory :: FilePath -> IO ()
makeDirectory path = ensureUnoccupied path >> createDirectory path

makeFile :: FilePath -> IO ()
makeFile path = ensureUnoccupied path >> createEmptyFile path

ensureUnoccupied :: FilePath -> IO ()
ensureUnoccupied path = do
  occupied <- pathExists path
  when occupied $ ioError (userError "대상 경로가 이미 존재합니다")
