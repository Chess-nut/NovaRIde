# Product

<!-- impeccable:product-schema 1 -->

## Platform

android

## Users

- **Primary: Angkas riders.** Motorcycle ride-hailing riders in the Philippines who wear the NovaRide smart helmet. They glance at the app while riding, with the phone on a handlebar mount: in traffic, in daylight, wearing gloves, with their attention on the road. Their job: know the helmet is connected and working, see their current speed and status, and get help fast after a crash or an SOS.
- **Secondary: guardians.** Family members linked to a rider with the rider's invite code. One rider can have many guardians; a guardian follows one rider for now. Their job: see the rider's alerts, live helmet location, online status, current speed, past incidents and a safety summary. The capstone paper calls this role *Emergency Contact*; the code, rules and tests call it `guardian`.
- **Out of scope for this file: dispatchers.** They work in the admin operations console (`lib/main_admin.dart`, a separate web entrypoint) and receive escalated alerts. The console gets its own brief.

## Product Purpose

NovaRide pairs an ESP32 smart helmet with this app to shorten emergency response after a motorcycle crash (the "Golden Hour") for ride-hailing riders. The helmet detects a true collision on the device itself, checks breath alcohol and reports GPS position. The app shows the rider the helmet's state, lets them cancel a false alarm or raise an SOS, and alerts their guardians and the TNVS operations console.

Success means a real crash reaches help quickly, and a false alarm is cancelled before it escalates.

NovaRide is the Group 13 capstone project for IT 400 at the Technological Institute of the Philippines.

## Positioning

Crash detection runs on the helmet (edge computing), and two sensors must agree before it fires: an MPU6050 accelerometer/gyroscope and a YL-99 impact switch. Road bumps and a dropped helmet are meant to be ignored. Detection does not depend on the phone noticing a fall. An MQ-3 sensor in the mouth vent adds preventive alcohol detection. The app is built specifically for Angkas riders and connects to a dispatcher console that runs the response workflow.

## Operating Context

- **Riding:** phone on a handlebar mount during trips. Screens are read in a glance, outdoors, often in direct sunlight, with gloved hands.
- **Crash flow:** when the helmet raises a crash, the app covers whatever screen is open with a 15-second countdown and an *I'm OK* button. Cancelling calls the alert off; doing nothing escalates it to the dispatcher. This works only while the app is open and in the foreground. Background delivery needs an Android foreground service and is future work.
- **SOS flow:** pressing SOS starts a 10-second countdown that can be cancelled, which guards against accidental presses. The app then alerts the TNVS operations console and the rider's guardians, and calls 122.
- **Response:** dispatchers move alerts through open → acknowledged → dispatched → resolved in the web console.
- **Development and demo:** one bench helmet streams telemetry. The app is built for Android and also inspected in Chrome's mobile view. The capstone panel evaluates it.

## Capabilities and Constraints

- **Stack:** Flutter with Riverpod and go_router; Firebase Auth (with email verification), Cloud Firestore, and Realtime Database for helmet telemetry (`deviceStatus` heartbeat every 30 seconds).
- **No billing anywhere.** The Firebase project is on the free Spark plan. Maps use OpenStreetMap through `flutter_map`, not Google Maps. Profile photos go to Cloudinary's free tier, not Firebase Storage.
- **Roles in the app:** rider and guardian.
- **Helmet states the rider sees:** connected, live, offline, alcohol detected.
- **Rider Home:** shows helmet status and current speed. Battery, hardware and signal tiles were removed from Home on purpose, and "Current trip" became "Current speed".
- **Emergency contacts:** a rider's list holds both linked guardian accounts and plain phone contacts.
- **Open decision:** current speed needs GPS speed in the helmet heartbeat. That firmware change is written but not yet flashed to the helmet.
- **Open decision:** the Firestore collection links (users → riders → alerts, plus guardianLinks) are planned to be simplified.

## Brand Commitments

- Name: **NovaRide** (the repository is spelled `NovaRIde`).

## Evidence on Hand

- **Figma file "NovaRide":** nine mobile frames (Dashboard, Analytics & History, Emergency Contacts, Emergency SOS states, Live Monitoring, Location Tracker). Names, numbers and places in those frames (for example "Juan dela Cruz", "Maria Santos", impact and GPS readings) are placeholders, not real data.
- **Real data:** one bench helmet writing to Realtime Database; Firestore seeded with a simulated fleet of 10 riders; rider R-001 linked to the project lead's account, with test alerts.
- **Docs:** `README.md`, `docs/ADMIN_MODULE.md`, `docs/FIRESTORE_SCHEMA.md`.
- **Do not fabricate:** testimonials, response-time results, crash statistics, ride counts, or partnerships with Angkas, Grab, JoyRide or any other TNVS operator. None exist.

## Product Principles

1. **Readable in a glance from a moving motorcycle.** The rider's eyes belong on the road; anything they must check while riding has to read instantly.
2. **A real crash must never go unreported.** When unsure, the safe default is to escalate.
3. **A false alarm must be easy to cancel.** Cancelling is one obvious action, available for the whole countdown.
4. **Show what helps someone act.** Riders and guardians see status, speed, alerts and location; hardware diagnostics stay off the rider's main screen.
5. **Free to run.** No feature may depend on a paid plan or a billing-enabled key.

## Accessibility & Inclusion

- Riders use the app at a glance, in direct sunlight, wearing gloves, while their attention is on traffic. Touch targets, text size and contrast must hold up under all three.
