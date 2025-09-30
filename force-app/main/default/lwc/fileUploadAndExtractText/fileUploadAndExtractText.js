import { LightningElement, api, wire, track } from 'lwc'; // Add @track
import { getRecord } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { loadScript } from 'lightning/platformResourceLoader'; // Import loadScript
import Mammoth_Min from '@salesforce/resourceUrl/mammoth_min'; // Import Mammoth_Min
import uploadFile from '@salesforce/apex/OpenAIController.uploadFile';
import startBatchProcessing from '@salesforce/apex/OpenAIController.startBatchProcessing'; // Import startBatchProcessing
import updateRFPDigitize from '@salesforce/apex/OpenAIController.updateRFPDigitize'; // Import updateRFPDigitize
// import getFileContent from '@salesforce/apex/OpenAIController.getFileContent'; // Import getFileContent (will be used after RFP creation)

import { NavigationMixin } from 'lightning/navigation';

import ACCOUNT_ID_FIELD from '@salesforce/schema/Opportunity.AccountId';
import PRIMARY_CONSULTANT_FIELD from '@salesforce/schema/Opportunity.PrimaryConsultant__c';
import CONSULTING_FIRM_FIELD from '@salesforce/schema/Opportunity.Primary_Consulting_Firm__c';
import SALES_SEASON_FIELD from '@salesforce/schema/Opportunity.Sales_Season1__c';

const FIELDS = [
    ACCOUNT_ID_FIELD,
    PRIMARY_CONSULTANT_FIELD,
    CONSULTING_FIRM_FIELD,
    SALES_SEASON_FIELD,
];

export default class FileUploadAndExtractText extends NavigationMixin(LightningElement) {
    @api recordId; // This recordId will be the Opportunity ID initially
    @track rfpRecordId; // To store the newly created RFP Id
    company = '';
    primaryConsultant = '';
    consultingFirm = '';
    year = '';
    fileName = '';
    showSpinner = false;
    uploading = false;
    fileData;

    // Properties for digitization from NewFileUploadAndExtractAsHtml
    @track isProcessing = false;
    @track mammothLoaded = false;
    textChunks = [];
    @track fileContentForDigitization = ''; // To hold base64 content for Mammoth
    @track currentRFPStatus = 'New'; // Initialize as New, will be updated by Apex call

    @wire(getRecord, {
        recordId: '$recordId',
        fields: FIELDS,
        optionalFields: [
            'Opportunity.Account.Name',
            'Opportunity.PrimaryConsultant__r.Name',
            'Opportunity.Primary_Consulting_Firm__r.Name'
        ]
    })
    wiredOpportunity({ error, data }) {
        if (data) {
            this.company = data.fields.Account?.displayValue || '';
            this.primaryConsultant = data.fields.PrimaryConsultant__r?.displayValue || '';
            this.consultingFirm = data.fields.Primary_Consulting_Firm__r?.displayValue || '';
            this.year = data.fields.Sales_Season1__c?.value || '';
        } else if (error) {
            this.toast('Error', error.body.message, 'error');
        }
    }

    connectedCallback() {
        // Load Mammoth.js when the component loads
        if (!this.mammothLoaded) {
            loadScript(this, Mammoth_Min)
                .then(() => {
                    this.mammothLoaded = true;
                })
                .catch(error => {
                    console.error('Mammoth.js failed to load:', error);
                    this.toast('Error', 'Failed to load document processor: ' + error.message, 'error');
                });
        }
    }

    handleInputChange(event) {
        const field = event.target.dataset.field;
        this[field] = event.target.value;
    }

    openfileUpload(event) {
        const file = event.target.files[0];
        if (file) {
            if (!file.name.toLowerCase().endsWith('.docx')) {
                this.toast(
                    'Invalid File Format',
                    'For optimal processing, we only accept Microsoft Word documents (.docx format). ' +
                    'Please convert your file to DOCX format and try again.',
                    'error'
                );
                return;
            }

            this.fileName = file.name;
            const reader = new FileReader();
            reader.onload = () => {
                const base64 = reader.result.split(',')[1];
                this.fileData = {
                    filename: file.name,
                    base64: base64,
                    recordId: this.recordId // This is still Opportunity ID
                };
                // Store the file content for potential direct processing later
                this.fileContentForDigitization = base64;
            };
            reader.readAsDataURL(file);
        }
    }

    saveRFPDocument() {
        if (!this.recordId || this.recordId.length < 15) {
            this.toast('Error', 'Invalid record ID: ' + this.recordId, 'error');
            return;
        }

        if (!this.fileData) {
            this.toast('Error', 'Please upload a file before clicking on Create RFP', 'error');
            return;
        }

        this.showSpinner = true;
        const { base64, filename, recordId } = this.fileData; // recordId here is OpportunityId

        uploadFile({
            base64,
            filename,
            recordId, // This is the Opportunity ID
            company: this.company,
            primaryConsultant: this.primaryConsultant,
            consultingFirm: this.consultingFirm,
        })
            .then((result) => {
                this.rfpRecordId = result.rfpId; // Store the newly created RFP ID
                this.fileData = null; // Clear file data as it's uploaded

                this.toast('Success', `${filename} uploaded successfully! Initiating RFP Review...`, 'success');

                // Immediately start the digitization process
                this.initiateRFPDigitization();


            })
            .catch(error => {
                console.error('Upload Error:', JSON.stringify(error));
                this.showSpinner = false;
                this.toast('Error', error.body ? error.body.message : 'Unknown error.', 'error');
            });
    }

    initiateRFPDigitization() {
        if (!this.mammothLoaded) {
            this.toast('Error', 'Document processor not loaded. Please try again.', 'error');
            this.showSpinner = false;
            return;
        }

        if (!this.fileContentForDigitization) {
            this.toast('Error', 'No file content to process for digitization.', 'error');
            this.showSpinner = false;
            return;
        }

        this.isProcessing = true; // Show spinner for digitization
        this.showSpinner = true; // Keep main spinner active

        // First, update RFP Digitize status
        updateRFPDigitize({ rfpId: this.rfpRecordId, newStatusDigitize: 'Digitization In-Progress' })
            .then(() => {
                this.processFileContentForDigitization(); // Call the processing method
            })
            .catch(error => {
                console.error('Error updating RFP status for digitization:', error);
                this.isProcessing = false;
                this.showSpinner = false;
                this.toast('Error', 'Failed to update RFP status for digitization: ' + error.body.message, 'error');
                this.closeQuickAction(); // Close if there's a problem
            });
    }

    processFileContentForDigitization() {
        const arrayBuffer = this.base64ToArrayBuffer(this.fileContentForDigitization);

        window.mammoth.convertToHtml({ arrayBuffer })
            .then((result) => {
                const jsonOutput = this.cleanAndFormatContent(result.value);
                this.textChunks = this.splitTextIntoChunks(jsonOutput); // Assign to textChunks
                this.startBatchProcessingForDigitization();
            })
            .catch(error => {
                console.error('Error during Mammoth.js conversion during digitization:', error);
                this.isProcessing = false;
                this.showSpinner = false;
                this.toast('Error', 'Failed to convert document for digitization: ' + error.message, 'error');
                this.closeQuickAction();
            });
    }

    base64ToArrayBuffer(base64) {
        const binaryString = window.atob(base64);
        const len = binaryString.length;
        const bytes = new Uint8Array(len);
        for (let i = 0; i < len; i++) {
            bytes[i] = binaryString.charCodeAt(i);
        }
        return bytes.buffer;
    }

    cleanAndFormatContent(htmlContent) {
        const output = [];
        let textBuffer = [];
        let position = 0;

        htmlContent.replace(/<table[^>]*>([\s\S]*?)<\/table>/gi, (match, tableHtml, offset) => {
            const textBefore = htmlContent.slice(position, offset)
                .replace(/<(\/p|\/div|br)[^>]*>/gi, '\n')
                .replace(/<[^>]+>/g, ' ')
                .trim();

            if (textBefore) textBuffer.push(textBefore);
            position = offset + match.length;

            const tableContent = this.processTable(tableHtml);
            if (tableContent) {
                const tableObj = {
                    type: "table",
                    content: tableContent
                };

                if (textBuffer.length > 0) {
                    output.push({
                        type: "text",
                        content: textBuffer.join('\n')
                    });
                    textBuffer = [];
                }
                output.push(tableObj);
            } else {
                const tableText = this.extractTableAsText(tableHtml);
                textBuffer.push(tableText);
            }
            return ''; // Replace the matched table HTML with an empty string
        });

        const finalText = htmlContent.slice(position)
            .replace(/<(\/p|\/div|br)[^>]*>/gi, '\n')
            .replace(/<[^>]+>/g, ' ')
            .trim();

        if (finalText) textBuffer.push(finalText);
        if (textBuffer.length > 0) {
            output.push({
                type: "text",
                content: textBuffer.join('\n')
            });
        }

        return JSON.stringify(output, null, 2);
    }

    processTable(tableHtml) {
        let rows = [];
        let maxColumns = 0;

        // Use a temporary DOM element to parse HTML and extract text
        const tempDiv = document.createElement('div');
        tempDiv.innerHTML = tableHtml;
        const trElements = tempDiv.querySelectorAll('tr');

        trElements.forEach(tr => {
            const cells = [];
            const tdThElements = tr.querySelectorAll('td, th');
            tdThElements.forEach(cell => {
                const cleaned = cell.innerText.replace(/\s+/g, ' ').trim();
                cells.push(cleaned);
            });
            if (cells.length > 0) {
                rows.push(cells);
                maxColumns = Math.max(maxColumns, cells.length);
            }
        });

        rows = rows.map(row =>
            [...row, ...Array(maxColumns - row.length).fill("")]
        );

        if (rows.length >= 3 && maxColumns >= 2) {
            return rows.reduce((acc, row, index) => {
                acc[`row${index + 1}`] = row.reduce((rowAcc, cell, cellIndex) => {
                    rowAcc[`col${cellIndex + 1}`] = cell || "";
                    return rowAcc;
                }, {});
                return acc;
            }, {});
        }

        return null;
    }

    extractTableAsText(tableHtml) {
        // Fallback for tables not meeting the structure criteria, extract as plain text
        const tempDiv = document.createElement('div');
        tempDiv.innerHTML = tableHtml;
        return tempDiv.innerText.replace(/\s+/g, ' ').trim();
    }


    splitTextIntoChunks(jsonText) {
        const CHUNK_SIZE = 4 * 1024; // 4 KB chunk size

        let chunks = [];

        try {
            const parsedData = JSON.parse(jsonText);

            let currentChunk = [];
            let currentLength = 2; // Starting with 2 to account for the array brackets in the chunk

            let buffer = null; // Holds version header + content together

            parsedData.forEach((item) => {
                const contentString = typeof item.content === 'object'
                    ? JSON.stringify(item.content)
                    : String(item.content).trim();

                const paragraphs = contentString.split('\n');

                for (let paraIndex = 0; paraIndex < paragraphs.length; paraIndex++) {
                    const paragraph = paragraphs[paraIndex].trim();
                    if (!paragraph) continue;

                    const isVersionStart = /^(\d+(\.\d+)+)/.test(paragraph);

                    if (isVersionStart) {
                        // If there's buffered version block, push it to currentChunk
                        if (buffer) {
                            const paraObject = { type: item.type, content: buffer }; // Assuming type is consistent or default 'text'
                            const paraString = JSON.stringify(paraObject);
                            const commaLength = currentChunk.length === 0 ? 0 : 1;

                            if (currentLength + paraString.length + commaLength <= CHUNK_SIZE) {
                                currentChunk.push(paraString);
                                currentLength += paraString.length + commaLength;
                            } else {
                                chunks.push(`[${currentChunk.join(',')}]`);
                                currentChunk = [paraString];
                                currentLength = 2 + paraString.length;
                            }
                            buffer = null;
                        }
                        // Start new buffer with this version line
                        buffer = paragraph;
                    } else {
                        // Add paragraph to buffer if version was pending
                        if (buffer) {
                            buffer += '\n' + paragraph;
                        } else {
                            buffer = paragraph;
                        }
                    }
                }
            });

            // Push the last buffered block
            if (buffer) {
                const paraObject = { type: 'text', content: buffer }; // Default type 'text' if not explicitly from item.type
                const paraString = JSON.stringify(paraObject);
                const commaLength = currentChunk.length === 0 ? 0 : 1;

                if (currentLength + paraString.length + commaLength <= CHUNK_SIZE) {
                    currentChunk.push(paraString);
                    currentLength += paraString.length + commaLength;
                } else {
                    chunks.push(`[${currentChunk.join(',')}]`);
                    currentChunk = [paraString];
                    currentLength = 2 + paraString.length;
                }
            }

            if (currentChunk.length > 0) {
                chunks.push(`[${currentChunk.join(',')}]`);
            }
        } catch (error) {
            console.error('Error parsing JSON for chunking:', error);
            // Fallback for non-JSON or parsing errors: chunk as plain text
            chunks = jsonText.match(new RegExp(`[\s\S]{1,${CHUNK_SIZE}}`, 'g')) || [];
        }

        // Merge small chunks into larger ones up to 8 KB
        const MAX_SIZE = 8 * 1024;
        let finalMergedChunks = [];
        let currentMergedChunkItems = [];
        let currentMergedChunkSize = 0;

        chunks.forEach((chunkStr) => {
            const parsedChunk = JSON.parse(chunkStr); // Each chunk is an array of objects
            const chunkByteSize = new Blob([chunkStr]).size; // Actual byte size of the stringified chunk

            if (currentMergedChunkSize + chunkByteSize <= MAX_SIZE) {
                currentMergedChunkItems.push(...parsedChunk);
                currentMergedChunkSize += chunkByteSize;
            } else {
                if (currentMergedChunkItems.length > 0) {
                    finalMergedChunks.push(JSON.stringify(currentMergedChunkItems));
                }
                currentMergedChunkItems = [...parsedChunk];
                currentMergedChunkSize = chunkByteSize;
            }
        });

        if (currentMergedChunkItems.length > 0) {
            finalMergedChunks.push(JSON.stringify(currentMergedChunkItems));
        }

        return finalMergedChunks;
    }

    startBatchProcessingForDigitization() {
        startBatchProcessing({
            rfpId: this.rfpRecordId,
            chunks: this.textChunks
        })
            .then(() => {
                this.isProcessing = false;
                this.showSpinner = false; // Hide main spinner
                this.toast('Success', 'RFP Review batch processing initiated successfully.', 'success');
                this.navigateToRFP(this.rfpRecordId); // Navigate after everything is done
                this.closeQuickAction();
            })
            .catch(error => {
                console.error('Error starting batch:', error);
                this.isProcessing = false;
                this.showSpinner = false;
                this.toast('Error', 'Failed to start batch processing for RFP review: ' + error.body.message, 'error');
                this.closeQuickAction();
            });
    }

    navigateToRFP(rfpId) {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: rfpId,
                objectApiName: 'RFP__c',
                actionName: 'view'
            }
        });
    }

    toast(title, message, variant) {
        this.dispatchEvent(
            new ShowToastEvent({
                title,
                message,
                variant
            })
        );
    }

    closeQuickAction() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }
}