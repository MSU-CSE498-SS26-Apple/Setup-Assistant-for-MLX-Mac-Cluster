//
//  TCPMessage.swift
//
//  Created by Amelia Marine on 1/27/26.
//

import Foundation
import Network

func sendJSON(_ message: [String: Any], over connection: NWConnection) {
    
    do {
           let payload = try JSONSerialization.data(withJSONObject: message) //turn JSON message into raw bytes
        
           /// Prefix each msg with its byte length so the receiver knows how much to read
           var length = UInt32(payload.count).bigEndian
        
           let header = Data(bytes: &length, count: 4)

           connection.send(content: header + payload, completion: .contentProcessed { error in
               if let error = error {
                   print("Send error:", error)
               }
           })
       } catch {
           print("Failed to serialize JSON:", error)
       }
}

func receiveJSON(
    from connection: NWConnection,
    handler: @escaping ([String: Any]) -> Void
) {
    /// Read header
    connection.receive(minimumIncompleteLength: 4, maximumLength: 4) {
        header, _, _, error in

        if let error = error {
            print("Receive header error:", error)
            return
        }

        guard let header = header else { return }

        let rawLength = header.withUnsafeBytes {
            $0.load(as: UInt32.self)
        }

        let payloadLength = UInt32(bigEndian: rawLength)

        /// Read JSON payload
        connection.receive(
            minimumIncompleteLength: Int(payloadLength),
            maximumLength: Int(payloadLength)
        ) { body, _, _, error in

            if let error = error {
                print("Receive body error:", error)
                return
            }

            guard
                let body = body,
                let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
            else {
                print("Invalid JSON payload")
                return
            }

            handler(json)

            /// Keep listening
            receiveJSON(from: connection, handler: handler)
        }
    }
}
