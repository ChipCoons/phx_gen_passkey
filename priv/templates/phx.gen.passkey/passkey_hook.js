// WebAuthn / Passkey hooks for Phoenix LiveView
//
// These hooks handle the browser-side WebAuthn API calls
// (navigator.credentials.create and navigator.credentials.get)
// and communicate with the server via pushEvent.

function base64UrlToBuffer(base64url) {
  const padding = '='.repeat((4 - base64url.length % 4) % 4)
  const base64 = base64url.replace(/-/g, '+').replace(/_/g, '/') + padding
  const binary = atob(base64)
  const buffer = new ArrayBuffer(binary.length)
  const view = new Uint8Array(buffer)
  for (let i = 0; i < binary.length; i++) {
    view[i] = binary.charCodeAt(i)
  }
  return buffer
}

function bufferToBase64Url(buffer) {
  const bytes = new Uint8Array(buffer)
  let binary = ''
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i])
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

export const PasskeyRegister = {
  mounted() {
    this.handleEvent("passkey_register_challenge", async (data) => {
      try {
        const publicKeyOptions = {
          challenge: base64UrlToBuffer(data.challenge),
          rp: data.rp,
          user: {
            id: base64UrlToBuffer(data.user.id),
            name: data.user.name,
            displayName: data.user.displayName
          },
          pubKeyCredParams: data.pubKeyCredParams,
          authenticatorSelection: data.authenticatorSelection,
          attestation: data.attestation,
          timeout: data.timeout
        }

        if (data.excludeCredentials) {
          publicKeyOptions.excludeCredentials = data.excludeCredentials.map(c => ({
            type: c.type,
            id: base64UrlToBuffer(c.id)
          }))
        }

        const credential = await navigator.credentials.create({ publicKey: publicKeyOptions })

        this.pushEvent("passkey_register_response", {
          attestation_object: bufferToBase64Url(credential.response.attestationObject),
          client_data_json: bufferToBase64Url(credential.response.clientDataJSON),
          credential_id: bufferToBase64Url(credential.rawId)
        })
      } catch (error) {
        this.pushEvent("passkey_register_error", { error: error.message })
      }
    })
  }
}

export const PasskeyAuthenticate = {
  mounted() {
    this.handleEvent("passkey_auth_challenge", async (data) => {
      try {
        const publicKeyOptions = {
          challenge: base64UrlToBuffer(data.challenge),
          rpId: data.rpId,
          userVerification: data.userVerification,
          timeout: data.timeout
        }

        if (data.allowCredentials && data.allowCredentials.length > 0) {
          publicKeyOptions.allowCredentials = data.allowCredentials.map(c => ({
            type: c.type,
            id: base64UrlToBuffer(c.id)
          }))
        }

        const assertion = await navigator.credentials.get({ publicKey: publicKeyOptions })

        this.pushEvent("passkey_auth_response", {
          raw_id: bufferToBase64Url(assertion.rawId),
          authenticator_data: bufferToBase64Url(assertion.response.authenticatorData),
          signature: bufferToBase64Url(assertion.response.signature),
          client_data_json: bufferToBase64Url(assertion.response.clientDataJSON)
        })
      } catch (error) {
        this.pushEvent("passkey_auth_error", { error: error.message })
      }
    })
  }
}
