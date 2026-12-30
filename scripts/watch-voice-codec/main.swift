import Foundation

let mode = CommandLine.arguments.dropFirst().first ?? ""
let blockSamples = CommandLine.arguments.dropFirst(2).first.flatMap(Int.init) ?? 1_600
let input = FileHandle.standardInput.readDataToEndOfFile()
var output = Data()

switch mode {
case "encode":
  var encoder = VoiceCodec.Encoder()
  let samples = stride(from: 0, to: input.count - 1, by: 2).compactMap { input.littleEndian(at: $0, as: Int16.self) }
  for start in stride(from: 0, to: samples.count, by: blockSamples) {
    let block = encoder.encode(Array(samples[start..<min(start + blockSamples, samples.count)]))
    output.appendLittleEndian(UInt32(block.count))
    output.append(block)
  }
case "decode":
  var offset = 0
  while let length = input.littleEndian(at: offset, as: UInt32.self) {
    let start = offset + 4
    let end = start + Int(length)
    guard end <= input.count, let samples = VoiceCodec.decode(input.subdata(in: start..<end)) else {
      FileHandle.standardError.write(Data("Invalid block at byte \(offset)\n".utf8))
      exit(1)
    }
    for sample in samples { output.appendLittleEndian(sample) }
    offset = end
  }
default:
  FileHandle.standardError.write(Data("Usage: watch-voice-codec encode|decode [block samples] < input > output\n".utf8))
  exit(2)
}

FileHandle.standardOutput.write(output)
