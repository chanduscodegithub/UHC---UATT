import { LightningElement, api, wire } from 'lwc';
import { getRecord } from 'lightning/uiRecordApi';
import getQuestionStats from '@salesforce/apex/RFPDocumentController.getQuestionStats';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import downloadAudit from '@salesforce/apex/RFPDocumentController.downloadAudit';


const RFP_FIELDS = ['RFP__c.Name'];
export default class RfpDocumentDownload extends LightningElement {
    @api recordId;
    stats;
    rfpName;
    isLoading = true;

    @wire(getRecord, { recordId: '$recordId', fields: RFP_FIELDS })
    wiredRFP({ error, data }) {
        if (data) {
            this.rfpName = data.fields.Name.value;
            this.loadStats();
        } else if (error) {
            this.showToast('Error', error.body.message, 'error');
        }
    }

    loadStats() {
        getQuestionStats({ rfpId: this.recordId })
            .then(result => {
                this.stats = result;
            })
            .catch(error => {
                this.showToast('Error', error.body.message, 'error');
            })
            .finally(() => {
                this.isLoading = false;
            });
    }

    // This handler seems to download all finalized questions, regardless of strategic type
    handleFinalizedDownload() {
        if (this.stats && this.stats.finalizedCount === 0) {
            this.showCustomWarningToast('Warning', 'No finalized answers available. Please review and finalize the answers before attempting to download.');
        } else {
            // For general "finalized only" download, questionFilterType should be 'all' or omitted
            this.downloadDocument(true, 'all'); 
        }
    }

    handleStrategicDownload() {
        if (this.stats?.strategicFinalized === 0) {
            this.showCustomWarningToast('Warning', 'No finalized strategic answers available. Please review and finalize the answers before attempting to download.');
        } else {
            // Call downloadDocument with finalizedOnly = true and questionFilterType = 'strategic'
            this.downloadDocument(true, 'strategic'); 
        }
    }

    handleNonStrategicDownload() {
        if (this.stats?.nonStrategicFinalized === 0) {
            this.showCustomWarningToast('Warning', 'No finalized non-strategic answers available.');
        } else {
            // Call downloadDocument with finalizedOnly = true and questionFilterType = 'non-strategic'
            this.downloadDocument(true, 'non-strategic'); 
        }
    }

    // Modified downloadDocument method to accept questionFilterType

    downloadDocument(finalizedOnly, questionFilterType) {
    // Set the picklist label based on type
    let downloadType = 'All Finalized Answers';
    if (questionFilterType === 'strategic') {
        downloadType = 'Strategic Finalized Answers';
    }

    // Call Apex to create audit record
    downloadAudit({
        downloadType: downloadType,
        numberOfQuestions: this.stats?.finalizedCount || 0,
            rfpId: this.recordId
    })
    .then(() => {
        // Proceed with the download
        const iframe = document.createElement('iframe');
        iframe.src = `/apex/RFP_Answer_Document?id=${this.recordId}&download=true&finalizedOnly=${finalizedOnly}&questionFilterType=${questionFilterType}`;
        iframe.style.display = 'none';
        document.body.appendChild(iframe);
        setTimeout(() => document.body.removeChild(iframe), 5000);
        this.closeModal();
    })
    .catch(error => {
    console.error('Audit logging failed:', error);
    const errorMessage = error?.body?.message || error?.message || JSON.stringify(error);
    this.showToast('Error', 'Audit log failed: ' + errorMessage, 'error');
    });
    }

    closeModal() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({
            title: title,
            message: message,
            variant: variant
        }));
    }

    // Custom warning toast with light brown color
    showCustomWarningToast(title, message) {
        const toastEvent = new ShowToastEvent({
            title: title,
            message: message,
            variant: 'warning',
            mode: 'pester'
        });
        this.dispatchEvent(toastEvent);
        
        // Wait for the toast to render then modify its style
        setTimeout(() => {
            const toast = this.template.querySelector('div.slds-notify_toast'); // Use this.template for shadow DOM
            if (toast) {
                // Light brown background color
                toast.style.backgroundColor = '#F4F1E8';
                // Darker brown text for better contrast
                toast.style.color = '#5C4B37';
                // Style the warning icon
                const icon = toast.querySelector('lightning-icon');
                if (icon) {
                    icon.style.color = '#FFB75D'; // Orange warning icon
                }
            }
        }, 10);
    }
}