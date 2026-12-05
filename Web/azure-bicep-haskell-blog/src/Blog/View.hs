module Blog.View
  ( Viewer
  , ViewerInfo (..)
  , renderEditForm
  , renderForbidden
  , renderIndex
  , renderLogin
  , renderNewForm
  , renderNotFound
  , renderPost
  , renderPreview
  , renderProfile
  , renderSignup
  , renderVerify
  ) where

import Data.Text (Text)
import Data.Text qualified as T
import Data.Time (UTCTime, defaultTimeLocale, formatTime)
import Text.Blaze.Html (preEscapedToHtml)
import Text.Blaze.Html5 (Html, (!))
import Text.Blaze.Html5 qualified as H
import Text.Blaze.Html5.Attributes qualified as A
import Text.Blaze.Internal (customAttribute)

import Blog.Org (renderOrg)
import Blog.Post (Post (..), PostView (..))
import Blog.Publish (PostTarget (..), Token (..))
import Blog.Routes qualified as R
import Blog.User (Theme (..), User (..), renderTheme)
import Blog.View.Assets (themeInitScript)

data ViewerInfo = ViewerInfo
  { viewerUserId :: Int
  , viewerName   :: Text
  , viewerTheme  :: Theme
  }

type Viewer = Maybe ViewerInfo

isOwner :: Viewer -> PostView -> Bool
isOwner (Just vi) pv = viewerUserId vi == postAuthorId (pvPost pv)
isOwner Nothing _    = False

authorLink :: PostView -> Html
authorLink (PostView p authorName) =
  H.a ! A.href (R.userPath (postAuthorId p)) $
    H.toHtml authorName

layout :: Viewer -> Text -> Html -> Html
layout viewer pageTitle inner = htmlRoot $ do
  H.head $ do
    H.meta ! A.charset "utf-8"
    H.meta ! A.name "viewport" ! A.content "width=device-width, initial-scale=1"
    H.title (H.toHtml pageTitle)
    H.script (preEscapedToHtml themeInitScript)
    H.link ! A.rel "stylesheet" ! A.href R.staticAppCss
    H.link ! A.rel "stylesheet" ! A.href R.staticAuthCss
  H.body $ do
    H.div ! A.class_ "container" $ do
      H.header $ do
        H.a ! A.href R.home ! A.class_ "brand" $ "Haskell Blog"
        H.div ! A.class_ "header-actions" $ do
          authNav viewer
          themeToggle viewer
      H.main inner
    H.script ! A.src R.staticThemeToggle ! A.defer "defer" $ mempty
  where
    htmlRoot = case viewer of
      Just vi ->
        H.docTypeHtml
          ! A.lang "ko"
          ! customAttribute "data-theme" (H.toValue (renderTheme (viewerTheme vi)))
      Nothing -> H.docTypeHtml ! A.lang "ko"

authNav :: Viewer -> Html
authNav (Just vi) =
  H.div ! A.class_ "auth-nav" $ do
    H.a ! A.href R.profile ! A.class_ "viewer" $ H.toHtml (viewerName vi)
    H.form ! A.method "post" ! A.action R.logout
      $ H.button ! A.type_ "submit" ! A.class_ "btn btn-link"
      $ "로그아웃"
authNav Nothing =
  H.div ! A.class_ "auth-nav" $ do
    H.a ! A.href R.login ! A.class_ "btn btn-link" $ "로그인"
    H.a ! A.href R.signup ! A.class_ "btn" $ "회원가입"

themeToggle :: Viewer -> Html
themeToggle viewer = tag "라이트"
  where
    tag = case viewer of
      Just _  -> btn ! customAttribute "data-auth" "1"
      Nothing -> btn
    btn =
      H.button
        ! A.type_ "button"
        ! A.id "theme-toggle"
        ! A.class_ "btn theme-toggle"
        ! customAttribute "aria-label" "테마 전환"

renderIndex :: Viewer -> [PostView] -> Int -> Bool -> Html
renderIndex viewer posts page hasNext = layout viewer "Haskell Blog" $ do
  case viewer of
    Just _ ->
      H.div ! A.class_ "toolbar"
        $ H.a ! A.href R.postsNew ! A.class_ "btn btn-primary"
        $ "새 글 작성"
    Nothing -> mempty
  case posts of
    [] -> H.p ! A.class_ "muted" $ "아직 작성된 글이 없습니다."
    _ -> do
      H.ul ! A.class_ "posts" $ mapM_ postItem posts
      pagination page hasNext
  where
    postItem :: PostView -> Html
    postItem pv@(PostView p _) = H.li $ do
      H.a ! A.href (R.postPath (postId p)) $
        H.toHtml (postTitle p)
      H.span ! A.class_ "meta" $ do
        H.toHtml (" · " :: Text)
        authorLink pv
        H.toHtml (" · " <> formatCreated (postCreatedAt p))

pagination :: Int -> Bool -> Html
pagination page hasNext =
  H.nav ! A.class_ "pagination" $ do
    prevLink
    nextLink
  where
    prevLink
      | page > 1 = H.a ! A.class_ "btn btn-link" ! A.href (pageHref (page - 1)) $ "← 이전"
      | otherwise = mempty
    nextLink
      | hasNext = H.a ! A.class_ "btn btn-link" ! A.href (pageHref (page + 1)) $ "다음 →"
      | otherwise = mempty
    pageHref :: Int -> H.AttributeValue
    pageHref n = H.toValue (R.home <> "?page=" <> T.pack (show n) :: Text)

renderPost :: Viewer -> PostView -> Html
renderPost viewer pv@(PostView p _) = layout viewer (postTitle p) $ do
  H.article $ do
    H.h2 (H.toHtml (postTitle p))
    H.p ! A.class_ "meta" $ do
      authorLink pv
      H.toHtml (" · " <> formatCreated (postCreatedAt p))
    H.div ! A.class_ "body" $ renderOrg (postBody p)
  ownerActions
  H.p $ H.a ! A.href R.home ! A.class_ "backlink" $ "← 목록으로"
  where
    ownerActions
      | isOwner viewer pv = H.div ! A.class_ "actions" $ do
          H.a
            ! A.href (R.postEditPath (postId p))
            ! A.class_ "btn"
            $ "수정"
          H.form
            ! A.method "post"
            ! A.action (R.postDeletePath (postId p))
            ! A.onsubmit "return confirm('정말 삭제하시겠습니까?')"
            $ H.button ! A.type_ "submit" ! A.class_ "btn btn-danger"
            $ "삭제"
      | otherwise = mempty

renderNewForm :: Viewer -> Text -> Text -> Html
renderNewForm viewer titleVal bodyVal = layout viewer "새 글 작성" $ do
  H.h2 "새 글 작성"
  H.form ! A.method "post" ! A.action R.postsPreview $ do
    H.div ! A.class_ "field" $ do
      H.label ! A.for "title" $ "제목"
      H.input
        ! A.type_ "text"
        ! A.name "title"
        ! A.id "title"
        ! A.required "required"
        ! A.value (H.toValue titleVal)
    orgEditorField bodyVal
    H.div ! A.class_ "actions" $ do
      H.button ! A.type_ "submit" ! A.class_ "btn btn-primary" $ "미리보기"
      H.a ! A.href R.home ! A.class_ "btn" $ "취소"

renderPreview :: Viewer -> PostTarget -> Text -> Text -> Token -> Html
renderPreview viewer target titleVal bodyVal tok = layout viewer "미리보기" $ do
  H.p ! A.class_ "muted" $ "미리보기 — 아직 저장되지 않았습니다."
  H.article $ do
    H.h2 (H.toHtml titleVal)
    H.div ! A.class_ "body" $ renderOrg bodyVal
  H.div ! A.class_ "actions" $ do
    H.form ! A.method "post" ! A.action publishAction $ do
      draftFields
      H.input ! A.type_ "hidden" ! A.name "token" ! A.value (H.toValue (unToken tok))
      H.button ! A.type_ "submit" ! A.class_ "btn btn-primary" $ "발행"
    H.form ! A.method "post" ! A.action reviseAction $ do
      draftFields
      H.button ! A.type_ "submit" ! A.class_ "btn" $ "수정"
  where
    (publishAction, reviseAction) = case target of
      NewTarget      -> (R.postsCollection, R.postsDraft)
      EditTarget pid -> (R.postEditPath pid, R.postDraftPath pid)

    draftFields :: Html
    draftFields = do
      H.input ! A.type_ "hidden" ! A.name "title" ! A.value (H.toValue titleVal)
      H.input ! A.type_ "hidden" ! A.name "body" ! A.value (H.toValue bodyVal)

renderEditForm :: Viewer -> Int -> Text -> Text -> Html
renderEditForm viewer pid titleVal bodyVal = layout viewer "글 수정" $ do
  H.h2 "글 수정"
  H.form
    ! A.method "post"
    ! A.action (R.postPreviewPath pid)
    $ do
      H.div ! A.class_ "field" $ do
        H.label ! A.for "title" $ "제목"
        H.input
          ! A.type_ "text"
          ! A.name "title"
          ! A.id "title"
          ! A.required "required"
          ! A.value (H.toValue titleVal)
      orgEditorField bodyVal
      H.div ! A.class_ "actions" $ do
        H.button ! A.type_ "submit" ! A.class_ "btn btn-primary" $ "미리보기"
        H.a
          ! A.href (R.postPath pid)
          ! A.class_ "btn"
          $ "취소"

renderNotFound :: Viewer -> Html
renderNotFound viewer = layout viewer "찾을 수 없음" $ do
  H.h2 "404"
  H.p ! A.class_ "muted" $ "요청한 글을 찾을 수 없습니다."
  H.p $ H.a ! A.href R.home ! A.class_ "backlink" $ "← 목록으로"

renderForbidden :: Viewer -> Html
renderForbidden viewer = layout viewer "권한 없음" $ do
  H.h2 "403"
  H.p ! A.class_ "muted" $ "이 글에 대한 권한이 없습니다. 작성자만 수정·삭제할 수 있습니다."
  H.p $ H.a ! A.href R.home ! A.class_ "backlink" $ "← 목록으로"

renderProfile :: Viewer -> User -> [PostView] -> Bool -> Maybe Text -> Html
renderProfile viewer user posts editable mErr = layout viewer (userName user) $ do
  H.section ! A.class_ "profile" $ do
    H.h2 (H.toHtml (userName user))
    H.p ! A.class_ "meta" $ H.toHtml ("가입: " <> formatCreated (userCreatedAt user))
    bioBlock
    editBlock
  H.h3 "작성한 글"
  case posts of
    [] -> H.p ! A.class_ "muted" $ "아직 작성한 글이 없습니다."
    _  -> H.ul ! A.class_ "posts" $ mapM_ postLink posts
  H.p $ H.a ! A.href R.home ! A.class_ "backlink" $ "← 목록으로"
  where
    bioBlock
      | T.null (T.strip (userBio user)) = H.p ! A.class_ "muted" $ "소개가 없습니다."
      | otherwise = H.p ! A.class_ "bio" $ H.toHtml (userBio user)
    editBlock
      | editable = do
          errorNote mErr
          profileEditForm user
          passwordForm
          themeForm (userTheme user)
      | otherwise = mempty
    postLink (PostView p _) = H.li $ do
      H.a ! A.href (R.postPath (postId p)) $
        H.toHtml (postTitle p)
      H.span ! A.class_ "meta" $ H.toHtml (" · " <> formatCreated (postCreatedAt p))

profileEditForm :: User -> Html
profileEditForm user =
  H.form ! A.method "post" ! A.action R.profile ! A.class_ "profile-edit" $ do
    H.div ! A.class_ "field" $ do
      H.label ! A.for "name" $ "표시 이름"
      H.input
        ! A.type_ "text"
        ! A.name "name"
        ! A.id "name"
        ! A.required "required"
        ! A.value (H.toValue (userName user))
    H.div ! A.class_ "field" $ do
      H.label ! A.for "bio" $ "소개"
      H.textarea ! A.name "bio" ! A.id "bio" ! A.rows "4" $ H.toHtml (userBio user)
    H.div ! A.class_ "actions"
      $ H.button ! A.type_ "submit" ! A.class_ "btn btn-primary"
      $ "프로필 저장"

passwordForm :: Html
passwordForm =
  H.form ! A.method "post" ! A.action R.profilePassword ! A.class_ "profile-edit" $ do
    H.h3 "비밀번호 변경"
    H.div ! A.class_ "field" $ do
      H.label ! A.for "current" $ "현재 비밀번호"
      H.input
        ! A.type_ "password"
        ! A.name "current"
        ! A.id "current"
        ! A.required "required"
        ! A.autocomplete "current-password"
    H.div ! A.class_ "field" $ do
      H.label ! A.for "new" $ "새 비밀번호 (8자 이상)"
      H.input
        ! A.type_ "password"
        ! A.name "new"
        ! A.id "new"
        ! A.required "required"
        ! customAttribute "minlength" "8"
        ! A.autocomplete "new-password"
    H.div ! A.class_ "field" $ do
      H.label ! A.for "confirm" $ "새 비밀번호 확인"
      H.input
        ! A.type_ "password"
        ! A.name "confirm"
        ! A.id "confirm"
        ! A.required "required"
        ! customAttribute "minlength" "8"
        ! A.autocomplete "new-password"
    H.div ! A.class_ "actions"
      $ H.button ! A.type_ "submit" ! A.class_ "btn btn-primary"
      $ "비밀번호 변경"

themeForm :: Theme -> Html
themeForm current =
  H.form ! A.method "post" ! A.action R.profileTheme ! A.class_ "profile-edit" $ do
    H.h3 "테마"
    H.p ! A.class_ "hint" $ "계정에 저장 — 어느 기기에서 로그인해도 이 테마로 시작합니다."
    H.div ! A.class_ "field" $ do
      themeRadio "light" "라이트" (current == Light)
      themeRadio "dark" "다크" (current == Dark)
    H.div ! A.class_ "actions"
      $ H.button ! A.type_ "submit" ! A.class_ "btn btn-primary"
      $ "테마 저장"
  where
    themeRadio :: H.AttributeValue -> Text -> Bool -> Html
    themeRadio val label checked =
      H.label ! A.class_ "theme-option" $ do
        radioEl
        H.toHtml label
      where
        radio = H.input ! A.type_ "radio" ! A.name "theme" ! A.value val
        radioEl
          | checked = radio ! A.checked "checked"
          | otherwise = radio

renderSignup :: Viewer -> Maybe Text -> Html
renderSignup viewer mErr = layout viewer "회원가입" $ do
  H.h2 "회원가입"
  errorNote mErr
  H.form ! A.method "post" ! A.action R.signup $ do
    H.div ! A.class_ "field" $ do
      H.label ! A.for "email" $ "이메일"
      H.input ! A.type_ "email" ! A.name "email" ! A.id "email" ! A.required "required"
    H.div ! A.class_ "field" $ do
      H.label ! A.for "name" $ "표시 이름"
      H.input ! A.type_ "text" ! A.name "name" ! A.id "name" ! A.required "required"
    H.div ! A.class_ "field" $ do
      H.label ! A.for "password" $ "비밀번호 (8자 이상)"
      H.input
        ! A.type_ "password"
        ! A.name "password"
        ! A.id "password"
        ! A.required "required"
        ! customAttribute "minlength" "8"
    H.div ! A.class_ "actions" $ do
      H.button ! A.type_ "submit" ! A.class_ "btn btn-primary" $ "가입"
      H.a ! A.href R.login ! A.class_ "btn btn-link" $ "이미 계정이 있나요? 로그인"

renderVerify :: Text -> Maybe Text -> Html
renderVerify email mErr = layout Nothing "이메일 인증" $ do
  H.h2 "이메일 인증"
  errorNote mErr
  H.p ! A.class_ "muted" $ H.toHtml (email <> " 으로 6자리 인증 코드를 보냈습니다. (10분 내 입력)")
  H.form ! A.method "post" ! A.action R.signupVerify $ do
    H.input ! A.type_ "hidden" ! A.name "email" ! A.value (H.toValue email)
    H.div ! A.class_ "field" $ do
      H.label ! A.for "code" $ "인증 코드"
      H.input
        ! A.type_ "text"
        ! A.name "code"
        ! A.id "code"
        ! A.required "required"
        ! A.autocomplete "one-time-code"
        ! customAttribute "inputmode" "numeric"
        ! customAttribute "pattern" "[0-9]{6}"
        ! customAttribute "maxlength" "6"
    H.div ! A.class_ "actions"
      $ H.button ! A.type_ "submit" ! A.class_ "btn btn-primary"
      $ "인증하고 가입 완료"
  H.form ! A.method "post" ! A.action R.signupResend $ do
    H.input ! A.type_ "hidden" ! A.name "email" ! A.value (H.toValue email)
    H.button ! A.type_ "submit" ! A.class_ "btn btn-link" $ "코드 다시 보내기"

renderLogin :: Viewer -> Maybe Text -> Html
renderLogin viewer mErr = layout viewer "로그인" $ do
  H.h2 "로그인"
  errorNote mErr
  H.form ! A.method "post" ! A.action R.login $ do
    H.div ! A.class_ "field" $ do
      H.label ! A.for "email" $ "이메일"
      H.input ! A.type_ "email" ! A.name "email" ! A.id "email" ! A.required "required"
    H.div ! A.class_ "field" $ do
      H.label ! A.for "password" $ "비밀번호"
      H.input ! A.type_ "password" ! A.name "password" ! A.id "password" ! A.required "required"
    H.div ! A.class_ "actions" $ do
      H.button ! A.type_ "submit" ! A.class_ "btn btn-primary" $ "로그인"
      H.a ! A.href R.signup ! A.class_ "btn btn-link" $ "회원가입"

errorNote :: Maybe Text -> Html
errorNote Nothing    = mempty
errorNote (Just msg) = H.p ! A.class_ "form-error" $ H.toHtml msg

formatCreated :: UTCTime -> Text
formatCreated = T.pack . formatTime defaultTimeLocale "%Y-%m-%d %H:%M"

orgHint :: Html
orgHint =
  H.p ! A.class_ "hint" $
    "Org 문법을 사용할 수 있습니다 — 제목 *, 굵게 *텍스트*, 기울임 /텍스트/, 코드 ~텍스트~, 목록 -, 링크 [[URL][설명]], 소스 #+begin_src ... #+end_src"

orgEditorField :: Text -> Html
orgEditorField bodyVal = H.div ! A.class_ "field" $ do
  H.label ! A.for "body" $ "내용"
  H.div ! A.class_ "org-split" $ do
    H.div ! A.class_ "org-pane" $ do
      H.div ! A.class_ "pane-label" $ "편집 · org-bullets"
      H.textarea ! A.name "body" ! A.id "body" ! A.rows "16" ! A.required "required" $
        H.toHtml bodyVal
      H.div ! A.id "org-editor" $ mempty
    H.div ! A.class_ "org-pane" $ do
      H.div ! A.class_ "pane-label" $ "미리보기"
      H.div ! A.id "org-preview" ! A.class_ "body" $ mempty
  orgHint
  H.script ! A.type_ "module" ! A.src R.staticOrgEditor $ mempty
