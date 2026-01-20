# Firebase Cloud Functions Setup

I've created all the necessary files for your Firebase Cloud Functions! Here's what you need to do to deploy them:

## Prerequisites

1. **Install Node.js** (if you don't have it):
   ```bash
   brew install node
   ```

2. **Install Firebase CLI**:
   ```bash
   npm install -g firebase-tools
   ```

## Setup Steps

### 1. Open Terminal and navigate to your project:
```bash
cd "/Users/neelsharma/Desktop/Projects/Just Us/Just Us"
```

### 2. Login to Firebase:
```bash
firebase login
```
This will open a browser window - sign in with your Google account (same one used for Firebase).

### 3. Install dependencies:
```bash
cd functions
npm install
cd ..
```

### 4. Deploy the Cloud Functions:
```bash
firebase deploy --only functions
```

### 5. Verify deployment:
- Go to [Firebase Console](https://console.firebase.google.com)
- Select your "justus-c8d9a" project
- Go to "Functions" section
- You should see `sendMomentNotification` listed

## What This Does

✅ **Automatic Notifications**: When someone sends a feeling or love note, the partner will automatically receive a push notification

✅ **Smart Content**: 
- Feeling: "Neel sent you ❤️"
- Love note: "Neel sent a love note" with the message content

✅ **Secure**: Server-side notification sending (much more secure than client-side)

## Testing

1. Send a quick feeling from one device
2. The partner should receive a push notification within seconds
3. Check function logs with: `firebase functions:log`

## Files Created

- `functions/index.js` - Main Cloud Function code
- `functions/package.json` - Dependencies
- `firebase.json` - Firebase configuration  
- `.firebaserc` - Project settings

## Troubleshooting

- **No notifications**: Check that both devices have FCM tokens saved in Firestore
- **Function errors**: Run `firebase functions:log` to see error details
- **Permission issues**: Make sure your Firestore security rules allow the function to read user data

Your app is now ready for real push notifications! 🎉 