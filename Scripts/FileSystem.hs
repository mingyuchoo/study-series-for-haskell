#!/usr/bin/env runghc


import System.Directory
    ( copyFile,
      createDirectoryIfMissing,
      doesDirectoryExist,
      doesFileExist,
      getCurrentDirectory,
      getFileSize,
      listDirectory,
      removeDirectoryRecursive,
      removeFile,
      renameFile )
import System.FilePath ( (</>), takeExtension, takeFileName )
import Control.Monad (filterM, when)
import qualified Data.ByteString as BS
import Data.List (isPrefixOf)

main :: IO ()
main = do
    putStrLn "=== Haskell 파일/디렉터리 조작 예제 ===\n"
    
    putStrLn "1. 디렉터리 생성"
    createDirectoryIfMissing True "test_dir/sub_dir"
    putStrLn "   test_dir/sub_dir 생성 완료\n"
    
    putStrLn "2. 현재 디렉터리"
    currentDir <- getCurrentDirectory
    putStrLn $ "   " ++ currentDir ++ "\n"
    
    putStrLn "3. 파일 쓰기"
    writeFile "test_dir/sample.txt" "Hello, Haskell!\n안녕하세요!"
    putStrLn "   test_dir/sample.txt 생성 완료\n"
    
    putStrLn "4. 파일 읽기"
    content <- readFile "test_dir/sample.txt"
    putStrLn $ "   내용: " ++ content ++ "\n"
    
    putStrLn "5. 파일에 추가"
    appendFile "test_dir/sample.txt" "\n추가된 내용"
    putStrLn "   내용 추가 완료\n"
    
    putStrLn "6. 파일 존재 확인"
    exists <- doesFileExist "test_dir/sample.txt"
    putStrLn $ "   sample.txt 존재: " ++ show exists ++ "\n"
    
    putStrLn "7. 디렉터리 내용"
    files <- listDirectory "test_dir"
    putStrLn "   test_dir 내용:"
    mapM_ (\f -> putStrLn $ "   - " ++ f) files
    putStrLn ""
    
    putStrLn "8. 파일 복사"
    copyFile "test_dir/sample.txt" "test_dir/sample_copy.txt"
    putStrLn "   sample_copy.txt 복사 완료\n"
    
    putStrLn "9. 파일 이름 변경"
    renameFile "test_dir/sample_copy.txt" "test_dir/renamed.txt"
    putStrLn "   renamed.txt로 이름 변경 완료\n"
    
    putStrLn "10. 파일 크기"
    size <- getFileSize "test_dir/sample.txt"
    putStrLn $ "   sample.txt 크기: " ++ show size ++ " bytes\n"
    
    putStrLn "11. 재귀적 디렉터리 탐색"
    allFiles <- listDirectoryRecursive "test_dir"
    putStrLn "   모든 파일/디렉터리:"
    mapM_ (\f -> putStrLn $ "   - " ++ f) allFiles
    putStrLn ""
    
    putStrLn "12. 파일 삭제"
    removeFile "test_dir/renamed.txt"
    putStrLn "   renamed.txt 삭제 완료\n"
    
    putStrLn "13. 디렉터리 삭제"
    removeDirectoryRecursive "test_dir"
    putStrLn "   test_dir 삭제 완료\n"
    
    putStrLn "=== 모든 작업 완료 ==="

listDirectoryRecursive :: FilePath -> IO [FilePath]
listDirectoryRecursive dir = do
    entries <- listDirectory dir
    let fullPaths = map (dir </>) entries
    files <- filterM doesFileExist fullPaths
    dirs <- filterM doesDirectoryExist fullPaths
    subFiles <- concat <$> mapM listDirectoryRecursive dirs
    return $ files ++ dirs ++ subFiles



filterByExtension :: String -> [FilePath] -> [FilePath]
filterByExtension ext = filter (\f -> takeExtension f == ext)

findFiles :: FilePath -> String -> IO [FilePath]
findFiles dir pattern = do
    allFiles <- listDirectoryRecursive dir
    return $ filter (pattern `isPrefixOf`) (map takeFileName allFiles)

safeWriteFile :: FilePath -> String -> IO ()
safeWriteFile path content = do
    exists <- doesFileExist path
    when exists $ copyFile path (path ++ ".backup")
    writeFile path content

isEmptyDirectory :: FilePath -> IO Bool
isEmptyDirectory dir = do
    contents <- listDirectory dir
    return $ null contents
