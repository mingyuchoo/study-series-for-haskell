{-# LANGUAGE OverloadedStrings #-}

module DomainSpec
  ( domainTests
  ) where

import Data.Time (UTCTime (..), fromGregorian, secondsToDiffTime)
import System.Environment (setEnv, unsetEnv)
import Test.HUnit

import Blog.Config (AppConfig (..), loadConfig)
import Blog.Email (Code (..), EmailSender (..), logEmailSender)
import Blog.Post (NewPost (..), Post (..), PostView (..))
import Blog.User
  ( NewUser (..)
  , Theme (..)
  , User (..)
  , UserError (..)
  , parseTheme
  , renderTheme
  )

mkTime :: UTCTime
mkTime = UTCTime (fromGregorian 2026 1 1) (secondsToDiffTime 0)

domainTests :: Test
domainTests = TestList [themeTests, userTypeTests, postTypeTests, configTests, emailTests]


themeTests :: Test
themeTests =
  TestList
    [ TestLabel "renderTheme 는 light/dark 로 직렬화한다" . TestCase $ do
        assertEqual "light" "light" (renderTheme Light)
        assertEqual "dark" "dark" (renderTheme Dark)
    , TestLabel "parseTheme 는 dark 만 Dark, 나머지는 Light" . TestCase $ do
        assertEqual "dark" Dark (parseTheme "dark")
        assertEqual "other" Light (parseTheme "system")
        assertEqual "empty" Light (parseTheme "")
    , TestLabel "Theme 의 Eq/Show 가 동작한다" . TestCase $ do
        assertBool "eq" (Light == Light && Dark == Dark)
        assertBool "neq" (Light /= Dark)
        assertEqual "show" "Light" (show Light)
    ]


userTypeTests :: Test
userTypeTests =
  TestList
    [ TestLabel "NewUser 필드 접근자와 Eq/Show" . TestCase $ do
        let nu = NewUser "a@b.com" "Alice" "hash"
        assertEqual "email" "a@b.com" (newUserEmail nu)
        assertEqual "name" "Alice" (newUserName nu)
        assertEqual "hash" "hash" (newUserPasswordHash nu)
        assertEqual "eq" nu (NewUser "a@b.com" "Alice" "hash")
        assertBool "show" (not (null (show nu)))
    , TestLabel "User 의 Eq/Show" . TestCase $ do
        let u = User 1 "a@b.com" "Alice" "bio" "hash" mkTime Light
        assertEqual "eq" u u
        assertBool "show" (not (null (show u)))
    , TestLabel "UserError 의 Eq/Show" . TestCase $ do
        assertEqual "taken" EmailTaken EmailTaken
        assertBool "neq" (EmailTaken /= OtherUserError "x")
        assertBool "show taken" (not (null (show EmailTaken)))
        assertBool "show other" (not (null (show (OtherUserError "boom"))))
    ]


postTypeTests :: Test
postTypeTests =
  TestList
    [ TestLabel "Post/PostView/NewPost 필드 접근자와 Eq/Show" . TestCase $ do
        let p = Post 1 "Title" "Body" mkTime 7
            pv = PostView p "Author"
            np = NewPost "T" "B"
        assertEqual "pvAuthorName" "Author" (pvAuthorName pv)
        assertEqual "pvPost" p (pvPost pv)
        assertEqual "newPostTitle" "T" (newPostTitle np)
        assertEqual "newPostBody" "B" (newPostBody np)
        assertEqual "post eq" p (Post 1 "Title" "Body" mkTime 7)
        assertEqual "view eq" pv (PostView p "Author")
        assertEqual "newpost eq" np (NewPost "T" "B")
        assertBool "post show" (not (null (show p)))
        assertBool "view show" (not (null (show pv)))
        assertBool "newpost show" (not (null (show np)))
    ]


configTests :: Test
configTests =
  TestList
    [ TestLabel "DATABASE_URL 이 없으면 Left 로 실패한다" . TestCase $ do
        unsetEnv "DATABASE_URL"
        unsetEnv "PORT"
        unsetEnv "PREVIEW_SECRET"
        unsetEnv "ALLOW_INSECURE_SECRET"
        r <- loadConfig
        case r of
          Left e  -> assertBool "error message present" (not (null e))
          Right _ -> assertFailure "DATABASE_URL 없이 Right 가 나왔다"
    , TestLabel "PREVIEW_SECRET·ALLOW_INSECURE_SECRET 모두 없으면 fail-closed(Left)" . TestCase $ do
        setEnv "DATABASE_URL" "postgresql://localhost/db"
        unsetEnv "PORT"
        unsetEnv "PREVIEW_SECRET"
        unsetEnv "ALLOW_INSECURE_SECRET"
        r <- loadConfig
        case r of
          Left e  -> assertBool "error message present" (not (null e))
          Right _ -> assertFailure "PREVIEW_SECRET 없이 Right 가 나왔다(fail-closed 위반)"
    , TestLabel "ALLOW_INSECURE_SECRET=1 이면 개발용 기본키로 로드된다(명시적 opt-in)" . TestCase $ do
        setEnv "DATABASE_URL" "postgresql://localhost/db"
        unsetEnv "PORT"
        unsetEnv "PREVIEW_SECRET"
        setEnv "ALLOW_INSECURE_SECRET" "1"
        r <- loadConfig
        case r of
          Left e -> assertFailure ("예상치 못한 실패: " <> e)
          Right c -> do
            assertEqual "default port" 8080 (configPort c)
            assertBool "insecure key flagged" (configInsecureKey c)
            assertEqual "dev key" "dev-insecure-secret-key" (configSecretKey c)
            assertEqual "db url" "postgresql://localhost/db" (configDatabaseUrl c)
        unsetEnv "ALLOW_INSECURE_SECRET"
    , TestLabel "PORT·PREVIEW_SECRET 가 있으면 그 값으로 로드된다" . TestCase $ do
        setEnv "DATABASE_URL" "postgresql://localhost/db"
        setEnv "PORT" "9090"
        setEnv "PREVIEW_SECRET" "topsecret"
        unsetEnv "ALLOW_INSECURE_SECRET"
        r <- loadConfig
        case r of
          Left e -> assertFailure ("예상치 못한 실패: " <> e)
          Right c -> do
            assertEqual "custom port" 9090 (configPort c)
            assertEqual "secret key" "topsecret" (configSecretKey c)
            assertBool "secure key" (not (configInsecureKey c))
        unsetEnv "PORT"
        unsetEnv "PREVIEW_SECRET"
    ]


emailTests :: Test
emailTests =
  TestList
    [ TestLabel "Code 의 Eq/Show" . TestCase $ do
        assertEqual "eq" (Code "123456") (Code "123456")
        assertBool "neq" (Code "111111" /= Code "222222")
        assertEqual "unCode" "123456" (unCode (Code "123456"))
        assertBool "show" (not (null (show (Code "123456"))))
    , TestLabel "logEmailSender 는 코드 발송을 IO 로 수행한다(stderr 출력)" . TestCase $
        sendCode logEmailSender "user@example.com" (Code "654321")
    ]
