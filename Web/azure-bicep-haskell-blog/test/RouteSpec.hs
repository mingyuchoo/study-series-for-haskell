module RouteSpec
  ( routeTests
  ) where

import Control.Monad.IO.Class (liftIO)
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BS8
import Data.ByteString.Lazy qualified as LBS
import Data.IORef
  ( IORef
  , atomicModifyIORef'
  , modifyIORef'
  , newIORef
  , readIORef
  , writeIORef
  )
import Data.List (find, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ord (Down (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime (..), fromGregorian, secondsToDiffTime)
import Network.HTTP.Types.Header (hContentType, hLocation)
import Network.Wai (Application, Request (..), defaultRequest)
import Network.Wai.Test
  ( SRequest (..)
  , SResponse (..)
  , Session
  , assertBody
  , assertBodyContains
  , assertHeader
  , assertStatus
  , request
  , runSession
  , setPath
  , srequest
  )
import Test.HUnit (Test (..), assertBool)
import Web.Scotty (scottyApp)

import Blog.App (Env (..), application)
import Blog.Email (Code (..), EmailSender (..))
import Blog.Keys (deriveKeys)
import Blog.Post (NewPost (..), Post (..), PostStore (..), PostView (..))
import Blog.User (NewUser (..), Theme (..), User (..), UserError (..), UserStore (..))
import Blog.Verification (PendingSignup (..), VerificationStore (..))

newInMemoryStore :: UserStore -> IO PostStore
newInMemoryStore ustore = do
  ref <- newIORef (Map.empty :: Map Int Post)
  counter <- newIORef (0 :: Int)
  let fixedTime = UTCTime (fromGregorian 2026 6 20) (secondsToDiffTime 0)
      toView :: Post -> IO PostView
      toView p = do
        name <- maybe "" userName <$> userById ustore (postAuthorId p)
        pure (PostView p name)
  pure
    PostStore
      { storeList = \limit offset ->
          readIORef ref
            >>= traverse toView
              . take limit
              . drop offset
              . sortOn (Down . postId)
              . Map.elems
      , storeListByAuthor = \authorId ->
          readIORef ref
            >>= traverse toView
              . sortOn (Down . postId)
              . filter ((== authorId) . postAuthorId)
              . Map.elems
      , storeGet = \pid ->
          readIORef ref >>= traverse toView . Map.lookup pid
      , storeInsert = \authorId (NewPost title body) -> do
          pid <- atomicModifyIORef' counter (\n -> (n + 1, n + 1))
          let p = Post pid title body fixedTime authorId
          modifyIORef' ref (Map.insert pid p)
          pure p
      , storeUpdate = \pid (NewPost title body) -> do
          m <- readIORef ref
          case Map.lookup pid m of
            Nothing -> pure Nothing
            Just old -> do
              let p = old {postTitle = title, postBody = body}
              modifyIORef' ref (Map.insert pid p)
              pure (Just p)
      , storeDelete = \pid -> do
          m <- readIORef ref
          case Map.member pid m of
            True  -> modifyIORef' ref (Map.delete pid) >> pure True
            False -> pure False
      }

newInMemoryUserStore :: IO UserStore
newInMemoryUserStore = do
  ref <- newIORef (Map.empty :: Map Int User)
  counter <- newIORef (0 :: Int)
  let fixedTime = UTCTime (fromGregorian 2026 6 20) (secondsToDiffTime 0)
      modifyUser uid f = do
        m <- readIORef ref
        case Map.lookup uid m of
          Nothing -> pure Nothing
          Just u -> do
            let u' = f u
            modifyIORef' ref (Map.insert uid u')
            pure (Just u')
  pure
    UserStore
      { userInsert = \(NewUser email name hash) -> do
          m <- readIORef ref
          case any ((== email) . userEmail) (Map.elems m) of
            True -> pure (Left EmailTaken)
            False -> do
              uid <- atomicModifyIORef' counter (\n -> (n + 1, n + 1))
              let u = User uid email name "" hash fixedTime Light
              modifyIORef' ref (Map.insert uid u)
              pure (Right u)
      , userByEmail = \email ->
          find ((== email) . userEmail) . Map.elems <$> readIORef ref
      , userById = \uid ->
          Map.lookup uid <$> readIORef ref
      , userUpdateProfile = \uid name bio ->
          modifyUser uid (\u -> u {userName = name, userBio = bio})
      , userUpdatePassword = \uid hash ->
          modifyUser uid (\u -> u {userPasswordHash = hash})
      , userUpdateTheme = \uid theme ->
          modifyUser uid (\u -> u {userTheme = theme})
      }

newInMemoryVerificationStore :: IO VerificationStore
newInMemoryVerificationStore = do
  ref <- newIORef (Map.empty :: Map Text PendingSignup)
  pure
    VerificationStore
      { storePending = \p -> modifyIORef' ref (Map.insert (pendingEmail p) p)
      , getPending = \email -> Map.lookup email <$> readIORef ref
      , bumpAttempts = \email ->
          modifyIORef' ref (Map.adjust (\p -> p {pendingAttempts = pendingAttempts p + 1}) email)
      , deletePending = \email -> modifyIORef' ref (Map.delete email)
      }

testSecret :: ByteString
testSecret = "test-app-secret"

mkApp :: IO Application
mkApp = fst <$> mkAppC

mkAppC :: IO (Application, IORef (Maybe Text))
mkAppC = do
  ustore <- newInMemoryUserStore
  store <- newInMemoryStore ustore
  vstore <- newInMemoryVerificationStore
  codeRef <- newIORef Nothing
  let sender = EmailSender (\_email (Code c) -> writeIORef codeRef (Just c))
      env =
        Env
          { envKeys = deriveKeys testSecret
          , envUsers = ustore
          , envPosts = store
          , envSender = sender
          , envVerify = vstore
          }
  app <- scottyApp (application env)
  pure (app, codeRef)

runGet :: ByteString -> Session SResponse
runGet path =
  request (setPath defaultRequest {requestMethod = "GET"} path)

runPostForm :: ByteString -> LBS.ByteString -> Session SResponse
runPostForm path body =
  srequest (SRequest req body)
  where
    req =
      setPath
        defaultRequest
          { requestMethod = "POST"
          , requestHeaders = [(hContentType, "application/x-www-form-urlencoded")]
          }
        path

defaultUser :: LBS.ByteString
defaultUser = "email=alice@example.com&name=Alice&password=secret12"

secondUser :: LBS.ByteString
secondUser = "email=bob@example.com&name=Bob&password=secret12"

formField :: ByteString -> LBS.ByteString -> Text
formField key form =
  let body = TE.decodeUtf8 (LBS.toStrict form)
      prefix = TE.decodeUtf8 key <> "="
      (_, after) = T.breakOn prefix body
   in T.takeWhile (/= '&') (T.drop (T.length prefix) after)

verifiedSignup :: IORef (Maybe Text) -> LBS.ByteString -> Session SResponse
verifiedSignup codeRef form = do
  _ <- runPostForm "/signup" form
  code <- maybe "" id <$> liftIO (readIORef codeRef)
  let email = formField "email" form
  runPostForm
    "/signup/verify"
    (LBS.fromStrict (TE.encodeUtf8 ("email=" <> email <> "&code=" <> code)))

withUser :: IORef (Maybe Text) -> Session a -> Session a
withUser codeRef body = verifiedSignup codeRef defaultUser >> body

decodeBody :: SResponse -> Text
decodeBody = TE.decodeUtf8 . LBS.toStrict . simpleBody

assertBodyHas :: Text -> SResponse -> Session ()
assertBodyHas needle r =
  liftIO
    ( assertBool
        ("본문에 있어야 할 문자열: " <> T.unpack needle)
        (needle `T.isInfixOf` decodeBody r)
    )

assertBodyExcludes :: Text -> SResponse -> Session ()
assertBodyExcludes needle r =
  liftIO
    ( assertBool
        ("본문에 없어야 할 문자열: " <> T.unpack needle)
        (not (needle `T.isInfixOf` decodeBody r))
    )

extractToken :: SResponse -> Text
extractToken r =
  let body = decodeBody r
      marker = "name=\"token\" value=\""
      (_, afterMarker) = T.breakOn marker body
      after = T.drop (T.length marker) afterMarker
   in T.takeWhile (/= '"') after

previewThenSubmit :: ByteString -> ByteString -> LBS.ByteString -> Session SResponse
previewThenSubmit previewPath submitPath form = do
  prev <- runPostForm previewPath form
  let tok = extractToken prev
  runPostForm submitPath (form <> "&token=" <> LBS.fromStrict (TE.encodeUtf8 tok))

publishViaPreview :: LBS.ByteString -> Session SResponse
publishViaPreview = previewThenSubmit "/posts/preview" "/posts"

updateViaPreview :: Int -> LBS.ByteString -> Session SResponse
updateViaPreview pid =
  previewThenSubmit (editPath "preview") (editPath "edit")
  where
    editPath seg = BS8.pack ("/posts/" ++ show pid ++ "/" ++ seg)

testHealth :: Test
testHealth = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runGet "/health"
    assertStatus 200 r
    assertBody "ok" r

testEmptyIndex :: Test
testEmptyIndex = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runGet "/"
    assertStatus 200 r

testNewButtonHiddenAnon :: Test
testNewButtonHiddenAnon = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runGet "/"
    assertStatus 200 r
    assertBodyExcludes "새 글 작성" r

testNewButtonShownAuth :: Test
testNewButtonShownAuth = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    r <- runGet "/"
    assertStatus 200 r
    assertBodyHas "새 글 작성" r

testNotFound :: Test
testNotFound = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runGet "/posts/999"
    assertStatus 404 r

testProtectedRedirectsAnon :: Test
testProtectedRedirectsAnon = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runGet "/posts/new"
    assertStatus 302 r
    assertHeader hLocation "/login" r

testSignupCreatesSession :: Test
testSignupCreatesSession = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    r <- runGet "/posts/new"
    assertStatus 200 r
    assertBodyContains "<form" r

testSignupRequiresVerification :: Test
testSignupRequiresVerification = TestCase $ do
  (app, _) <- mkAppC
  flip runSession app $ do
    s <- runPostForm "/signup" defaultUser
    assertStatus 200 s
    r <- runGet "/posts/new"
    assertStatus 302 r
    assertHeader hLocation "/login" r

testSignupWrongCode :: Test
testSignupWrongCode = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- runPostForm "/signup" defaultUser
    real <- maybe "" id <$> liftIO (readIORef codeRef)
    let wrong = case real of
          "000000" -> "111111"
          _        -> "000000"
    v <-
      runPostForm
        "/signup/verify"
        (LBS.fromStrict (TE.encodeUtf8 ("email=alice@example.com&code=" <> wrong)))
    assertStatus 400 v
    r <- runGet "/posts/new"
    assertStatus 302 r

testSignupDuplicateEmail :: Test
testSignupDuplicateEmail = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- verifiedSignup codeRef defaultUser
    r <- runPostForm "/signup" defaultUser
    assertStatus 400 r

testLoginWrongPassword :: Test
testLoginWrongPassword = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- verifiedSignup codeRef defaultUser
    r <- runPostForm "/login" "email=alice@example.com&password=wrongpass"
    assertStatus 400 r

testLoginLogoutFlow :: Test
testLoginLogoutFlow = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- verifiedSignup codeRef defaultUser
    _ <- runPostForm "/logout" ""
    anon <- runGet "/posts/new"
    assertStatus 302 anon
    loginResp <- runPostForm "/login" "email=alice@example.com&password=secret12"
    assertStatus 302 loginResp
    ok <- runGet "/posts/new"
    assertStatus 200 ok

testCreateAndRead :: Test
testCreateAndRead = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    c <- publishViaPreview "title=Hello&body=World"
    assertStatus 302 c
    assertHeader hLocation "/posts/1" c
    r <- runGet "/posts/1"
    assertStatus 200 r
    assertBodyContains "Hello" r

testPublishWithoutTokenRejected :: Test
testPublishWithoutTokenRejected = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    c <- runPostForm "/posts" "title=Hello&body=World"
    assertStatus 400 c
    r <- runGet "/posts/1"
    assertStatus 404 r

testPublishTamperedRejected :: Test
testPublishTamperedRejected = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    prev <- runPostForm "/posts/preview" "title=Hello&body=World"
    let tok = extractToken prev
    c <-
      runPostForm
        "/posts"
        ("title=Hello&body=Tampered&token=" <> LBS.fromStrict (TE.encodeUtf8 tok))
    assertStatus 400 c
    r <- runGet "/posts/1"
    assertStatus 404 r

testPreview :: Test
testPreview = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    p <- runPostForm "/posts/preview" "title=Draft&body=Hello"
    assertStatus 200 p
    assertBodyContains "Draft" p
    assertBodyContains "Hello" p
    assertBodyContains "action=\"/posts\"" p
    assertBodyContains "action=\"/posts/draft\"" p
    r <- runGet "/posts/1"
    assertStatus 404 r

testDraftBack :: Test
testDraftBack = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    d <- runPostForm "/posts/draft" "title=Keep&body=Me"
    assertStatus 200 d
    assertBodyContains "<form" d
    assertBodyContains "Keep" d
    assertBodyContains "Me" d

testUpdate :: Test
testUpdate = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=Old&body=B"
    u <- updateViaPreview 1 "title=New&body=B2"
    assertStatus 302 u
    assertHeader hLocation "/posts/1" u
    r <- runGet "/posts/1"
    assertBodyContains "New" r

testUpdateWithoutTokenRejected :: Test
testUpdateWithoutTokenRejected = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=Old&body=B"
    u <- runPostForm "/posts/1/edit" "title=New&body=B2"
    assertStatus 400 u
    r <- runGet "/posts/1"
    assertBodyContains "Old" r

testCrossTargetTokenRejected :: Test
testCrossTargetTokenRejected = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=Old&body=B"
    prev <- runPostForm "/posts/preview" "title=New&body=B2"
    let tok = extractToken prev
    u <-
      runPostForm
        "/posts/1/edit"
        ("title=New&body=B2&token=" <> LBS.fromStrict (TE.encodeUtf8 tok))
    assertStatus 400 u
    r <- runGet "/posts/1"
    assertBodyContains "Old" r

testDelete :: Test
testDelete = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=Doomed&body=B"
    d <- runPostForm "/posts/1/delete" ""
    assertStatus 302 d
    assertHeader hLocation "/" d
    r <- runGet "/posts/1"
    assertStatus 404 r

testOwnershipForbidden :: Test
testOwnershipForbidden = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- verifiedSignup codeRef defaultUser
    _ <- publishViaPreview "title=Alice&body=Post"
    _ <- runPostForm "/logout" ""
    _ <- verifiedSignup codeRef secondUser
    e <- runGet "/posts/1/edit"
    assertStatus 403 e
    d <- runPostForm "/posts/1/delete" ""
    assertStatus 403 d
    r <- runGet "/posts/1"
    assertStatus 200 r

testProfileShowsOwnPosts :: Test
testProfileShowsOwnPosts = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=MyPost&body=B"
    r <- runGet "/profile"
    assertStatus 200 r
    assertBodyContains "Alice" r
    assertBodyContains "MyPost" r

testProfileUpdate :: Test
testProfileUpdate = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    u <- runPostForm "/profile" "name=Alice&bio=Hello+there"
    assertStatus 302 u
    r <- runGet "/profile"
    assertBodyContains "Hello there" r

testPublicProfile :: Test
testPublicProfile = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=PubPost&body=B"
    r <- runGet "/users/1"
    assertStatus 200 r
    assertBodyContains "Alice" r
    assertBodyContains "PubPost" r

testPasswordChange :: Test
testPasswordChange = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- verifiedSignup codeRef defaultUser
    c <- runPostForm "/profile/password" "current=secret12&new=newpass12&confirm=newpass12"
    assertStatus 302 c
    assertHeader hLocation "/profile" c
    _ <- runPostForm "/logout" ""
    old <- runPostForm "/login" "email=alice@example.com&password=secret12"
    assertStatus 400 old
    new <- runPostForm "/login" "email=alice@example.com&password=newpass12"
    assertStatus 302 new

testPasswordWrongCurrent :: Test
testPasswordWrongCurrent = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    r <- runPostForm "/profile/password" "current=wrong-pw&new=newpass12&confirm=newpass12"
    assertStatus 400 r

testPasswordMismatch :: Test
testPasswordMismatch = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    r <- runPostForm "/profile/password" "current=secret12&new=newpass12&confirm=different1"
    assertStatus 400 r

testPasswordTooShort :: Test
testPasswordTooShort = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    r <- runPostForm "/profile/password" "current=secret12&new=short&confirm=short"
    assertStatus 400 r

testThemeSave :: Test
testThemeSave = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    s <- runPostForm "/profile/theme" "theme=dark"
    assertStatus 302 s
    r <- runGet "/profile"
    assertStatus 200 r
    assertBodyHas "data-theme=\"dark\"" r

testGetSignupPage :: Test
testGetSignupPage = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runGet "/signup"
    assertStatus 200 r
    assertBodyContains "<form" r

testGetLoginPage :: Test
testGetLoginPage = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runGet "/login"
    assertStatus 200 r
    assertBodyContains "<form" r

testSignupValidationEmptyName :: Test
testSignupValidationEmptyName = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runPostForm "/signup" "email=a@b.com&name=&password=secret12"
    assertStatus 400 r

testSignupValidationShortPassword :: Test
testSignupValidationShortPassword = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runPostForm "/signup" "email=a@b.com&name=Alice&password=short"
    assertStatus 400 r

testVerifyNotFound :: Test
testVerifyNotFound = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runPostForm "/signup/verify" "email=ghost@example.com&code=000000"
    assertStatus 400 r

testVerifyTooManyAttempts :: Test
testVerifyTooManyAttempts = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- runPostForm "/signup" defaultUser
    real <- maybe "" id <$> liftIO (readIORef codeRef)
    let wrong = case real of
          "111111" -> "222222"
          _        -> "111111"
        wrongForm = LBS.fromStrict (TE.encodeUtf8 ("email=alice@example.com&code=" <> wrong))
    rs <- mapM (const (runPostForm "/signup/verify" wrongForm)) [1 .. 6 :: Int]
    mapM_ (assertStatus 400) rs

testResendCode :: Test
testResendCode = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- runPostForm "/signup" defaultUser
    rr <- runPostForm "/signup/resend" "email=alice@example.com"
    assertStatus 200 rr
    newCodeVal <- maybe "" id <$> liftIO (readIORef codeRef)
    v <-
      runPostForm
        "/signup/verify"
        (LBS.fromStrict (TE.encodeUtf8 ("email=alice@example.com&code=" <> newCodeVal)))
    assertStatus 302 v
    ok <- runGet "/posts/new"
    assertStatus 200 ok

testResendNotFound :: Test
testResendNotFound = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runPostForm "/signup/resend" "email=ghost@example.com"
    assertStatus 400 r

testIndexListsPosts :: Test
testIndexListsPosts = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=IndexPost&body=B"
    r <- runGet "/"
    assertStatus 200 r
    assertBodyContains "IndexPost" r
    assertBodyHas "Alice" r

testIndexListsPostsAnon :: Test
testIndexListsPostsAnon = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- withUser codeRef (publishViaPreview "title=AnonView&body=B")
    _ <- runPostForm "/logout" ""
    r <- runGet "/"
    assertStatus 200 r
    assertBodyContains "AnonView" r

testEditFormRendered :: Test
testEditFormRendered = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=Editable&body=Body"
    r <- runGet "/posts/1/edit"
    assertStatus 200 r
    assertBodyContains "Editable" r
    assertBodyContains "action=\"/posts/1/preview\"" r

testEditDraftBack :: Test
testEditDraftBack = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    _ <- publishViaPreview "title=Old&body=B"
    d <- runPostForm "/posts/1/draft" "title=Kept&body=Stay"
    assertStatus 200 d
    assertBodyContains "Kept" d
    assertBodyContains "Stay" d

testPreviewFragment :: Test
testPreviewFragment = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runPostForm "/preview-fragment" "body=*heading*"
    assertStatus 200 r
    assertBodyContains "<b>heading</b>" r

testProfileEmptyName :: Test
testProfileEmptyName = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ withUser codeRef $ do
    r <- runPostForm "/profile" "name=&bio=x"
    assertStatus 400 r

testPublicProfileNotFound :: Test
testPublicProfileNotFound = TestCase $ do
  app <- mkApp
  flip runSession app $ do
    r <- runGet "/users/999"
    assertStatus 404 r

testPostViewAnon :: Test
testPostViewAnon = TestCase $ do
  (app, codeRef) <- mkAppC
  flip runSession app $ do
    _ <- withUser codeRef (publishViaPreview "title=Readable&body=Body")
    _ <- runPostForm "/logout" ""
    r <- runGet "/posts/1"
    assertStatus 200 r
    assertBodyContains "Readable" r
    assertBodyExcludes "삭제" r

routeTests :: Test
routeTests =
  TestList
    [ testHealth
    , testEmptyIndex
    , testNewButtonHiddenAnon
    , testNewButtonShownAuth
    , testNotFound
    , testProtectedRedirectsAnon
    , testSignupCreatesSession
    , testSignupRequiresVerification
    , testSignupWrongCode
    , testSignupDuplicateEmail
    , testLoginWrongPassword
    , testLoginLogoutFlow
    , testCreateAndRead
    , testPublishWithoutTokenRejected
    , testPublishTamperedRejected
    , testPreview
    , testDraftBack
    , testUpdate
    , testUpdateWithoutTokenRejected
    , testCrossTargetTokenRejected
    , testDelete
    , testOwnershipForbidden
    , testProfileShowsOwnPosts
    , testProfileUpdate
    , testPublicProfile
    , testPasswordChange
    , testPasswordWrongCurrent
    , testPasswordMismatch
    , testPasswordTooShort
    , testThemeSave
    , testGetSignupPage
    , testGetLoginPage
    , testSignupValidationEmptyName
    , testSignupValidationShortPassword
    , testVerifyNotFound
    , testVerifyTooManyAttempts
    , testResendCode
    , testResendNotFound
    , testIndexListsPosts
    , testIndexListsPostsAnon
    , testEditFormRendered
    , testEditDraftBack
    , testPreviewFragment
    , testProfileEmptyName
    , testPublicProfileNotFound
    , testPostViewAnon
    ]
