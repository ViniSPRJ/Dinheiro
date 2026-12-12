struct Envelope<Value: Decodable>: Decodable {
    let status: String
    let data: Value
}
