module Domain.Language exposing
    ( Language(..)
    , languageId
    , parseLanguage
    , toggleLanguage
    )


type Language
    = English
    | Korean


languageId : Language -> String
languageId language =
    case language of
        English ->
            "en"

        Korean ->
            "ko"


parseLanguage : String -> Language
parseLanguage raw =
    if String.startsWith "ko" (String.toLower raw) then
        Korean

    else
        English


toggleLanguage : Language -> Language
toggleLanguage language =
    case language of
        English ->
            Korean

        Korean ->
            English
