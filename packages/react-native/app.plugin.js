// The Expo config plugin: declares in the app's iOS privacy manifest what invisit collects, so the
// App Store privacy report and the manifest agree. Add "@invisitdev/react-native" to plugins.
// CommonJS on purpose: Expo requires a package's app.plugin.js.

const PURPOSE = 'NSPrivacyCollectedDataTypePurposeAnalytics'

/* Linked to the user only when the app identifies one; never used for tracking. The user id is
   the one the app passes to identify. */
const COLLECTED = [
  'NSPrivacyCollectedDataTypeDeviceID',
  'NSPrivacyCollectedDataTypeUserID',
  'NSPrivacyCollectedDataTypeProductInteraction',
  'NSPrivacyCollectedDataTypeCrashData',
  'NSPrivacyCollectedDataTypeCoarseLocation',
]

module.exports = function withInvisit(config) {
  const ios = config.ios ?? {}
  const manifests = ios.privacyManifests ?? {}
  const types = [...(manifests.NSPrivacyCollectedDataTypes ?? [])]
  for (const type of COLLECTED) {
    const index = types.findIndex((entry) => entry.NSPrivacyCollectedDataType === type)
    if (index !== -1) {
      const purposes = types[index].NSPrivacyCollectedDataTypePurposes ?? []
      if (!purposes.includes(PURPOSE)) {
        types[index] = {
          ...types[index],
          NSPrivacyCollectedDataTypePurposes: [...purposes, PURPOSE],
        }
      }
      continue
    }
    types.push({
      NSPrivacyCollectedDataType: type,
      NSPrivacyCollectedDataTypeLinked: true,
      NSPrivacyCollectedDataTypeTracking: false,
      NSPrivacyCollectedDataTypePurposes: [PURPOSE],
    })
  }
  return {
    ...config,
    ios: {
      ...ios,
      privacyManifests: {
        ...manifests,
        NSPrivacyTracking: manifests.NSPrivacyTracking ?? false,
        NSPrivacyCollectedDataTypes: types,
      },
    },
  }
}
