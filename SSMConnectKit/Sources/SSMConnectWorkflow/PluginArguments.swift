import Foundation
import SSMConnectDomain

/// The Session Manager plugin reads the session response from its private environment.
/// Its command line carries the environment variable name and the non-secret request parameters.
package enum PluginArguments {
    package static let portForwardDocument = "AWS-StartPortForwardingSession"
    package static let sessionResponseKey = "AWS_SSM_START_SESSION_RESPONSE"

    package static func portForward(session: SSMSessionResponse, region: String, instanceId: String,
                                    localPort: Int, remotePort: Int) throws -> (arguments: [String], environment: [String: String]) {
        let parameters: [String: Any] = [
            "Target": instanceId,
            "DocumentName": portForwardDocument,
            "Parameters": ["portNumber": [String(remotePort)], "localPortNumber": [String(localPort)]],
        ]
        let parameterJSON = String(decoding: try JSONSerialization.data(withJSONObject: parameters), as: UTF8.self)
        return ([sessionResponseKey, region, "StartSession", "", parameterJSON],
                [sessionResponseKey: try session.pluginSessionJSON()])
    }
}
