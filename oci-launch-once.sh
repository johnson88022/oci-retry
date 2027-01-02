#!/bin/bash
set -u
DISPLAY_NAME="Binance-Auto-Trading"
VCN_NAME="vcn-vibe"
TENANCY="${OCI_TENANCY_OCID:?missing OCI_TENANCY_OCID}"
SSH_PUBKEY='ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDMQft/0cm04wn5J7E3JKtgcJVNeKiHQq6iB34jDWmaBNMmV+/37+ZMJDQ2TwehLLV3kIKnx4Nr6ZxMOCZzaBaKRqyQenoolR4KJdA3O4NSMevVN5ssJHETYVQuUzLMHRXhEpvd54SmDfRLyPP1h+/RSzqjkkxCYQjkWifWcUunJnqnCFEvhbG5n/rSjE3rgMDxgvH7t7H7N633iXISEHWYkfrDcFeZyvolP037QuYkRqpt00oYuNva0BaqT07sF0jtK61cuxRl5xpJjPJJ9KJQ81JNt/f6OZ5fpa/y54vPTF354CdgRPP5Xb36oXImRa79kHsjrxFbKaB75l/7/MJN ssh-key-2027-01-01'
EXISTING=$(oci compute instance list --compartment-id "$TENANCY" --display-name "$DISPLAY_NAME" --query "length(data[?\"lifecycle-state\"!='TERMINATED' && \"lifecycle-state\"!='TERMINATING'])" --raw-output) || exit 1
if [ "${EXISTING:-0}" != "0" ]; then echo "Instance already exists. Disable this workflow."; exit 0; fi
if [ -f /tmp/oci-ids.env ]; then
  . /tmp/oci-ids.env
else
    AD=$(oci iam availability-domain list --compartment-id "$TENANCY" --query 'data[0].name' --raw-output) || exit 1
  VCN_ID=$(oci network vcn list --compartment-id "$TENANCY" --display-name "$VCN_NAME" --query 'data[0].id' --raw-output) || exit 1
  SUBNET_ID=$(oci network subnet list --compartment-id "$TENANCY" --vcn-id "$VCN_ID" --query "data[?contains(\"display-name\",'public')].id | [0]" --raw-output) || exit 1
  IMAGE_ID=$(oci compute image list --compartment-id "$TENANCY" --operating-system "Canonical Ubuntu" --operating-system-version "24.04" --shape VM.Standard.A1.Flex --sort-by TIMECREATED --sort-order DESC --query "data[?contains(\"display-name\",'Minimal')==\`false\`].id | [0]" --raw-output) || exit 1
  printf 'AD=%s\nVCN_ID=%s\nSUBNET_ID=%s\nIMAGE_ID=%s\n' "$AD" "$VCN_ID" "$SUBNET_ID" "$IMAGE_ID" > /tmp/oci-ids.env
fi
KEY_FILE=$(mktemp)
printf '%s\n' "$SSH_PUBKEY" > "$KEY_FILE"
OUT=$(oci compute instance launch --availability-domain "$AD" --compartment-id "$TENANCY" --display-name "$DISPLAY_NAME" --shape VM.Standard.A1.Flex --shape-config '{"ocpus":2,"memoryInGBs":12}' --image-id "$IMAGE_ID" --subnet-id "$SUBNET_ID" --assign-public-ip true --ssh-authorized-keys-file "$KEY_FILE" --boot-volume-size-in-gbs 100 2>&1)
RC=$?
rm -f "$KEY_FILE"
if [ $RC -eq 0 ]; then echo "Instance created successfully!"; echo "$OUT" | head -c 2000; exit 0; fi
if echo "$OUT" | grep -qi "out of host capacity\|Out of capacity"; then echo "Out of capacity, retry next schedule."; exit 0; fi
if echo "$OUT" | grep -qi "TooManyRequests"; then echo "Rate limited (429), retry next schedule."; exit 0; fi
echo "Launch failed:"; echo "$OUT" | tail -c 2000; exit 1
