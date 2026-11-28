{-# LANGUAGE DataKinds         #-}
{-# LANGUAGE OverloadedStrings #-}

module DerivingSpec
  ( derivingTests
  ) where

import Data.Time (UTCTime (..), fromGregorian, secondsToDiffTime)
import Test.HUnit

import Blog.Email (Code (..))
import Blog.Post (NewPost (..), Post (..), PostView (..))
import Blog.Publish (PostTarget (..), Token (..), mkDraft, signDraft, verifyPreviewed)
import Blog.User (NewUser (..), Theme (..), User (..), UserError (..))
import Blog.Verification (CodeCheck (..), PendingSignup (..))

mkTime :: UTCTime
mkTime = UTCTime (fromGregorian 2026 1 1) (secondsToDiffTime 0)

eqShow :: (Eq a, Show a) => a -> a -> Assertion
eqShow same other = do
  assertBool "reflexive ==" (same == same)
  assertBool "distinct /=" (same /= other)
  assertBool "not (same == other)" (not (same == other))
  assertBool "show non-empty" (length (show same) > 0)
  assertBool "show other non-empty" (length (show other) > 0)
  assertBool "showList non-empty" (length (show [same, other]) > 0)

derivingTests :: Test
derivingTests =
  TestList
    [ themeDeriving
    , userDeriving
    , postDeriving
    , emailDeriving
    , publishDeriving
    , verificationDeriving
    ]


themeDeriving :: Test
themeDeriving =
  TestLabel "Theme 파생 Show/Eq" . TestCase $ do
    eqShow Light Dark
    assertEqual "show Light" "Light" (show Light)
    assertEqual "show Dark" "Dark" (show Dark)

userDeriving :: Test
userDeriving =
  TestLabel "User/NewUser/UserError 파생 Show/Eq" . TestCase $ do
    let u = User 1 "a@b.com" "Alice" "bio" "hash" mkTime Light
    eqShow u u {userId = 2}
    eqShow u u {userEmail = "z@b.com"}
    eqShow u u {userName = "Bob"}
    eqShow u u {userBio = "other"}
    eqShow u u {userPasswordHash = "h2"}
    eqShow u u {userTheme = Dark}
    let nu = NewUser "a@b.com" "Alice" "hash"
    eqShow nu nu {newUserEmail = "z@b.com"}
    eqShow nu nu {newUserName = "Bob"}
    eqShow nu nu {newUserPasswordHash = "h2"}
    eqShow EmailTaken (OtherUserError "boom")
    eqShow (OtherUserError "a") (OtherUserError "b")
    assertEqual "show EmailTaken" "EmailTaken" (show EmailTaken)


postDeriving :: Test
postDeriving =
  TestLabel "Post/PostView/NewPost 파생 Show/Eq" . TestCase $ do
    let p = Post 1 "Title" "Body" mkTime 7
    eqShow p p {postId = 2}
    eqShow p p {postTitle = "Other"}
    eqShow p p {postBody = "Other"}
    eqShow p p {postAuthorId = 8}
    let pv = PostView p "Author"
    eqShow pv pv {pvAuthorName = "Other"}
    eqShow pv pv {pvPost = p {postId = 99}}
    let np = NewPost "T" "B"
    eqShow np np {newPostTitle = "X"}
    eqShow np np {newPostBody = "Y"}


emailDeriving :: Test
emailDeriving =
  TestLabel "Code 파생 Show/Eq" . TestCase $ do
    eqShow (Code "123456") (Code "654321")
    assertBool "show shows digits" ('1' `elem` show (Code "123456"))


publishDeriving :: Test
publishDeriving =
  TestLabel "Article/PostTarget/Token 파생 Show/Eq" . TestCase $ do
    eqShow NewTarget (EditTarget 1)
    eqShow (EditTarget 1) (EditTarget 2)
    assertEqual "show NewTarget" "NewTarget" (show NewTarget)
    let t1 = signDraft "k" NewTarget (mkDraft "t" "b")
        t2 = signDraft "k" NewTarget (mkDraft "t" "different")
    eqShow t1 t2
    assertBool "token show non-empty" (length (show (unToken t1)) > 0)
    let d1 = mkDraft "t" "b"
        d2 = mkDraft "t" "other"
    eqShow d1 d2
    case verifyPreviewed "k" NewTarget "t" "b" t1 of
      Just a1 -> assertBool "previewed show non-empty" (length (show a1) > 0)
      Nothing -> assertFailure "올바른 토큰의 검증이 실패했다"


verificationDeriving :: Test
verificationDeriving =
  TestLabel "PendingSignup/CodeCheck 파생 Show/Eq" . TestCase $ do
    let pend = PendingSignup "a@b.com" "Alice" "pwhash" "codehash" mkTime 0
    eqShow pend pend {pendingEmail = "z@b.com"}
    eqShow pend pend {pendingName = "Bob"}
    eqShow pend pend {pendingPasswordHash = "h2"}
    eqShow pend pend {pendingCodeHash = "c2"}
    eqShow pend pend {pendingAttempts = 3}
    eqShow Valid Expired
    eqShow Expired TooManyAttempts
    eqShow TooManyAttempts WrongCode
    assertEqual "show Valid" "Valid" (show Valid)
