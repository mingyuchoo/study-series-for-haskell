module Golden exposing (changeRequest, createRequest, created, deleteRequest, deleted, snapshot, updated, whoAmIResponse)

{-| protobuf로 인코딩한 바이트(16진수)입니다. 제3의 구현인 `buf convert`로 만들었고, 백엔드의
ContractSpec과 이 폴더의 CodecTest가 각자 같은 값을 쓰는지 확인합니다.
-}


snapshot : String
snapshot =
    "0a6d0a370a03742d31120b5155494320eab3b5ebb68018012205616c6963652a0b0880a4a7da0610c0a9d33a320b0880a4a7da0610c0a9d33a38010a320a03742d31120b5155494320eab3b5ebb68018032205616c6963652a0b0880a4a7da0610c0a9d33a32060881a4a7da063802"


created : String
created =
    "12370a03742d31120b5155494320eab3b5ebb68018012205616c6963652a0b0880a4a7da0610c0a9d33a320b0880a4a7da0610c0a9d33a3801"


updated : String
updated =
    "1a320a03742d31120b5155494320eab3b5ebb68018032205616c6963652a0b0880a4a7da0610c0a9d33a32060881a4a7da063802"


deleted : String
deleted =
    "2203742d31"


createRequest : String
createRequest =
    "0a0b5155494320eab3b5ebb680"


changeRequest : String
changeRequest =
    "0a03742d31100318ac02"


deleteRequest : String
deleteRequest =
    "0a03742d31"


whoAmIResponse : String
whoAmIResponse =
    "0a05616c696365121e675250432d576562202f20485454502f33202f2051554943202f205544501801"
