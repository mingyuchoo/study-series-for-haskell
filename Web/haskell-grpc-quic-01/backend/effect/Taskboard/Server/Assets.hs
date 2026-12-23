{-| 빌드된 프론트엔드. 시작할 때 메모리로 읽으므로 요청 경로가 파일 시스템에 닿지
않습니다.
-}
module Taskboard.Server.Assets (Assets, StoredAsset (..), loadAssets, lookupAsset) where

import Crypto.Hash (Digest, SHA256, hash)
import Data.ByteString (ByteString)
import Data.ByteString qualified as B
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import System.Directory (doesDirectoryExist, doesFileExist, listDirectory, pathIsSymbolicLink)
import System.FilePath ((</>))
import Taskboard.Interface.Routing qualified as Routing
import Taskboard.Server.Log (Level (..), Logger)

newtype Assets = Assets (Map ByteString StoredAsset)

data StoredAsset = StoredAsset
    { contentType :: !ByteString
    , etag :: !ByteString
    -- ^ 내용의 해시. 바뀌지 않은 파일을 브라우저가 다시 받지 않게 합니다.
    , content :: !ByteString
    }

loadAssets :: Logger -> FilePath -> IO Assets
loadAssets logger root = do
    present <- doesDirectoryExist root
    if present
        then Assets . Map.fromList <$> collect root ""
        else do
            logger Warn (T.pack root <> " 에 프론트엔드 빌드가 없습니다. scripts/run.sh build 를 실행하세요")
            pure (Assets Map.empty)

lookupAsset :: Assets -> ByteString -> Maybe StoredAsset
lookupAsset (Assets files) path = Map.lookup (Routing.assetKey path) files

newAsset :: ByteString -> ByteString -> StoredAsset
newAsset key content =
    StoredAsset
        { contentType = Routing.contentTypeFor key
        , etag = "\"" <> encodeUtf8 (T.pack (show (hash content :: Digest SHA256))) <> "\""
        , content
        }

collect :: FilePath -> String -> IO [(ByteString, StoredAsset)]
collect directory prefix = concat <$> (listDirectory directory >>= traverse entry)
  where
    entry name = do
        let path = directory </> name
            key = prefix <> name
        -- 심볼릭 링크를 따라가지 않으므로 빌드 폴더 밖의 파일은 담기지 않습니다.
        link <- pathIsSymbolicLink path
        isDirectory <- doesDirectoryExist path
        isFile <- doesFileExist path
        if
            | link -> pure []
            | isDirectory -> collect path (key <> "/")
            | isFile -> do
                content <- B.readFile path
                let encoded = encodeUtf8 (T.pack key)
                pure [(encoded, newAsset encoded content)]
            | otherwise -> pure []
