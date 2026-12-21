module Presentation.Translations exposing (Translations, forLanguage)

import Domain.Language exposing (Language(..))
import Presentation.Translations.Catalog exposing (Catalog)
import Presentation.Translations.English as English
import Presentation.Translations.Korean as Korean


type alias Translations =
    Catalog


forLanguage : Language -> Translations
forLanguage language =
    case language of
        English ->
            English.catalog

        Korean ->
            Korean.catalog
