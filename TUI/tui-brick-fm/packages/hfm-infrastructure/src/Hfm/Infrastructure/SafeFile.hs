{-# LANGUAGE CApiFFI #-}
{-# LANGUAGE CPP     #-}

-- | File primitives that stay safe when another user can write to the
-- directories involved or prepared their contents.
module Hfm.Infrastructure.SafeFile
  ( copyDirectoryWith
  , copyRegularFile
  , createEmptyFile
  , readRegularFile
  , removeTree
  ) where

import Data.ByteString qualified as BS

#if defined(mingw32_HOST_OS)
import Data.Bits ((.&.))

import System.Directory
  ( copyFile
  , createDirectory
  , listDirectory
  , removeDirectory
  , removeDirectoryLink
  , removeFile
  )
import System.FilePath ((</>))
import System.IO (IOMode (ReadMode), withBinaryFile)
import System.Win32.File
  ( cREATE_NEW
  , closeHandle
  , createFile
  , fILE_ATTRIBUTE_DIRECTORY
  , fILE_ATTRIBUTE_NORMAL
  , fILE_ATTRIBUTE_REPARSE_POINT
  , fILE_SHARE_NONE
  , gENERIC_WRITE
  , getFileAttributes
  )
#else
import Control.Exception
  ( IOException
  , bracket
  , bracketOnError
  , catch
  , finally
  , onException
  , throwIO
  , try
  )
import Control.Monad (unless)

import Data.Bits ((.&.))

import Foreign.C (CInt (..), CString, Errno (..), eLOOP, eNOTDIR, throwErrnoPathIfMinus1_)

import GHC.IO.Exception (ioe_errno)

import System.IO (Handle, hClose, hSetBinaryMode)
import System.Posix.Directory (DirStream, closeDirStream, createDirectory, readDirStream)
import System.Posix.Directory.Fd (unsafeOpenDirStreamFd)
import System.Posix.Files
  ( fileMode
  , getFdStatus
  , getSymbolicLinkStatus
  , isRegularFile
  , removeLink
  , setFdMode
  )
import System.Posix.Internals (withFilePath)
import System.Posix.IO
  ( OpenFileFlags (..)
  , OpenMode (..)
  , closeFd
  , defaultFileFlags
  , dup
  , fdToHandle
  , openFd
  , openFdAt
  )
import System.Posix.Types (Fd (..), FileMode)
#endif

-- | Create @target@, run the action that fills it, then apply the permissions
-- of @source@. The directory is private to the user until it is complete.
copyDirectoryWith :: FilePath -> FilePath -> IO () -> IO ()

-- | Copy a regular file to a path that must not exist yet.
copyRegularFile :: FilePath -> FilePath -> IO ()

-- | Create an empty file. Creation is exclusive, so a file that appears after
-- the caller checked the path is never truncated.
createEmptyFile :: FilePath -> IO ()

-- | Read at most the given number of bytes, refusing devices and pipes, which
-- could block forever.
readRegularFile :: Int -> FilePath -> IO BS.ByteString

-- | Delete a file, a link or a whole directory without following links.
removeTree :: FilePath -> IO ()

#if defined(mingw32_HOST_OS)
copyDirectoryWith _ target fill = do
  createDirectory target
  fill

copyRegularFile = copyFile

createEmptyFile path =
  createFile path gENERIC_WRITE fILE_SHARE_NONE Nothing cREATE_NEW fILE_ATTRIBUTE_NORMAL Nothing >>= closeHandle

readRegularFile limit path = withBinaryFile path ReadMode (`BS.hGet` limit)

removeTree path = do
  attributes <- getFileAttributes path
  let has flag = attributes .&. flag /= 0
  case (has fILE_ATTRIBUTE_DIRECTORY, has fILE_ATTRIBUTE_REPARSE_POINT) of
    (True, True)  -> removeDirectoryLink path
    (True, False) -> do
      names <- listDirectory path
      mapM_ (removeTree . (path </>)) names
      removeDirectory path
    (False, _)    -> removeFile path
#else
foreign import capi unsafe "unistd.h unlinkat"
  c_unlinkat :: CInt -> CString -> CInt -> IO CInt

foreign import capi "fcntl.h value AT_FDCWD"
  atCurrentDirectory :: CInt

foreign import capi "fcntl.h value AT_REMOVEDIR"
  atRemoveDirectory :: CInt

copyDirectoryWith source target fill = do
  mode <- fileMode <$> getSymbolicLinkStatus source
  createDirectory target 0o700
  fill
  bracket (openDirectoryAt Nothing target) closeFd $ \directoryFd ->
    -- Keep the sticky bit: dropping it would let others delete entries.
    applyMode directoryFd (mode .&. 0o1777)

copyRegularFile source target =
  bracket (openRegularFile True source) (hClose . snd) $ \(mode, input) ->
    bracketOnError (createTarget mode) (\output -> hClose output `finally` removeLink target) $ \output -> do
      copyContents input output
      hClose output
  where
    createTarget mode = do
      -- Exclusive creation keeps the promise never to overwrite a target,
      -- even when it appears after the caller checked for it.
      fd <- openFd target WriteOnly defaultFileFlags
        { exclusive = True, creat = Just 0o600, cloexec = True }
      -- The copy belongs to the current user, so set-user-ID and set-group-ID
      -- bits from someone else's file must not carry over.
      (applyMode fd (mode .&. 0o777) >> binaryHandle fd) `onException` closeFd fd

createEmptyFile path =
  openFd path WriteOnly defaultFileFlags { exclusive = True, creat = Just 0o666, cloexec = True } >>= closeFd

readRegularFile limit path =
  bracket (openRegularFile False path) (hClose . snd) ((`BS.hGet` limit) . snd)

removeTree = removeTreeAt Nothing

-- | Descend through directory descriptors rather than paths. Replacing a
-- directory with a link during deletion therefore cannot redirect it elsewhere.
removeTreeAt :: Maybe Fd -> FilePath -> IO ()
removeTreeAt parent name = do
  opened <- try (openDirectoryAt parent name)
  case opened of
    Left err
      | notDirectory err -> unlinkAt parent name 0
      | otherwise -> throwIO err
    Right directoryFd -> do
      (directoryNames directoryFd >>= mapM_ (removeTreeAt (Just directoryFd))) `finally` closeFd directoryFd
      unlinkAt parent name atRemoveDirectory
  where
    notDirectory :: IOException -> Bool
    notDirectory err = (Errno <$> ioe_errno err) `elem` [Just eNOTDIR, Just eLOOP]

unlinkAt :: Maybe Fd -> FilePath -> CInt -> IO ()
unlinkAt parent name flags = withFilePath name $ \cName ->
  throwErrnoPathIfMinus1_ "unlinkat" name (c_unlinkat (maybe atCurrentDirectory (\(Fd fd) -> fd) parent) cName flags)

openDirectoryAt :: Maybe Fd -> FilePath -> IO Fd
openDirectoryAt parent name = openFdAt parent name ReadOnly defaultFileFlags
  { directory = True, nofollow = True, cloexec = True }

directoryNames :: Fd -> IO [FilePath]
directoryNames directoryFd = bracket open closeDirStream (collect [])
  where
    -- The stream owns and closes its descriptor, so give it a duplicate.
    open = do
      duplicate <- dup directoryFd
      unsafeOpenDirStreamFd duplicate `onException` closeFd duplicate
    collect :: [FilePath] -> DirStream -> IO [FilePath]
    collect names stream = do
      name <- readDirStream stream
      case name of
        ""   -> pure names
        "."  -> collect names stream
        ".." -> collect names stream
        _    -> collect (name : names) stream

-- | Check the opened descriptor, not the path, so the file cannot change in
-- between. Non-blocking mode keeps opening a pipe from waiting for a writer.
openRegularFile :: Bool -> FilePath -> IO (FileMode, Handle)
openRegularFile refuseLink path = do
  fd <- openFd path ReadOnly defaultFileFlags
    { nofollow = refuseLink, nonBlock = True, noctty = True, cloexec = True }
  flip onException (closeFd fd) $ do
    status <- getFdStatus fd
    unless (isRegularFile status) $ ioError (userError "특수 파일은 열 수 없습니다")
    handle <- binaryHandle fd
    pure (fileMode status, handle)

binaryHandle :: Fd -> IO Handle
binaryHandle fd = do
  handle <- fdToHandle fd
  hSetBinaryMode handle True
  pure handle

copyContents :: Handle -> Handle -> IO ()
copyContents input output = do
  chunk <- BS.hGetSome input 262144
  unless (BS.null chunk) $ BS.hPut output chunk >> copyContents input output

-- | Some file systems have no permissions. The restrictive creation mode then
-- stays in place.
applyMode :: Fd -> FileMode -> IO ()
applyMode fd mode = setFdMode fd mode `catch` ignore
  where
    ignore :: IOException -> IO ()
    ignore _ = pure ()
#endif
